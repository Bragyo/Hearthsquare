-- Before and after a war of Banners over Azeroth, inside the war window: choosing an
-- army, the war rules, inviting guildmates, an invite that came in, the options and the
-- result. The war itself is UI/BannersWar.lua.
local _, HSQ = ...
local War, B, K, Board = HSQ.BannersWar, HSQ.Banners, HSQ.WarKit, HSQ.BannersBoard
local L, Util = HSQ.L, HSQ.Util
local fmt = string.format

---------------------------------------------------------------------------
-- Choosing an army
---------------------------------------------------------------------------
local CARD_W, CARD_H, CARD_Y = 160, 272, 520

local function summary(d)
  local seats = d.seats or #d.races
  return fmt("%s, %s, %s", B.ModeName(d.mode), B.MapName(d.map), Util.Plural(seats, L["1 army"], L["%d armies"]))
end

function War:ShowSetup()
  local f = self.frame
  if self.war then self.war:Hide() end
  if not self.setup then self:BuildSetup() end
  self:Overlay(nil)
  f.title:SetText(L["Banners over Azeroth"])
  f.state:SetText("")
  f.opts:Hide()
  self.setup:Show()
  self:SetupRefresh()
end

function War:BuildSetup()
  local f = self.frame
  local s = CreateFrame("Frame", nil, f)
  s:SetPoint("TOPLEFT", 0, -58); s:SetPoint("BOTTOMRIGHT")
  self.setup = s
  s.picture = s:CreateTexture(nil, "BACKGROUND", nil, -6)
  s.picture:SetPoint("TOPLEFT", 2, 0); s.picture:SetPoint("TOPRIGHT", -2, 0); s.picture:SetHeight(690)
  local low = K.Fade(s, "VERTICAL", 1, 0, "dark", "BORDER")
  low:SetPoint("BOTTOMLEFT", 2, 140); low:SetPoint("BOTTOMRIGHT", -2, 140); low:SetHeight(400)
  local floor = K.Fill(s, "dark", 1, "BORDER")
  floor:SetPoint("BOTTOMLEFT", 2, 2); floor:SetPoint("BOTTOMRIGHT", -2, 2); floor:SetHeight(138)
  local high = K.Fade(s, "VERTICAL", 0, 0.8, "dark", "BORDER", 1)
  high:SetPoint("TOPLEFT", 2, 0); high:SetPoint("TOPRIGHT", -2, 0); high:SetHeight(210)
  s.head = K.Text(s, 62, "gold", "title", "CENTER")
  s.head:SetPoint("TOP", 0, -34)
  s.head:SetText(L["Choose your army"]); K.Fit(s.head, 1200, 30)
  s.line = K.Text(s, 19, "cream", nil, "CENTER")
  s.line:SetPoint("TOP", 0, -112)

  s.cards = {}
  local gap = (War.WIDE - 40 - 8 * CARD_W) / 7
  s.stage = HSQ.BannersStage.New(s, War.WIDE, War.HIGH - 58, s:GetFrameLevel() + 6)
  for i, race in ipairs(B.RACES) do
    local c = CreateFrame("Button", nil, s)
    c:SetSize(CARD_W, CARD_H)
    c.race, c.x = race, 20 + (i - 1) * (CARD_W + gap)
    c:SetFrameLevel(s:GetFrameLevel() + 2)
    K.Fill(c, "dark"):SetAllPoints()
    local side = B.HORDE[race]
    local back = K.Fill(c, "dark", 1, "BORDER")
    back:SetPoint("TOPLEFT"); back:SetPoint("BOTTOMRIGHT", 0, 72)
    -- fixed color: the blue of the Alliance and the red of the Horde behind the figures
    if side then back:SetColorTexture(0.36, 0.10, 0.06, 1) else back:SetColorTexture(0.10, 0.20, 0.40, 1) end -- fixed color: the two sides
    local fade = K.Fade(c, "VERTICAL", 0.85, 0, "dark", "ARTWORK")
    fade:SetAllPoints(back)
    local plate = K.Fill(c, "wine", 1, "ARTWORK", 1)
    plate:SetPoint("BOTTOMLEFT"); plate:SetPoint("BOTTOMRIGHT"); plate:SetHeight(72)
    local over = CreateFrame("Frame", nil, c)
    over:SetAllPoints(); over:SetFrameLevel(s:GetFrameLevel() + 10)
    c.frame = K.Frame(over)
    c.glow = K.Edge(over, "bright", 4, 5, "BACKGROUND")
    c.name = K.Text(over, 21, "gold", "title", "CENTER")
    c.name:SetPoint("BOTTOM", 0, 36)
    c.name:SetText(B.Army(race)); K.Fit(c.name, CARD_W - 14, 12)
    c.city = K.Text(over, 13, "cream", nil, "CENTER")
    c.city:SetPoint("BOTTOM", 0, 15)
    c.city:SetText(B.City(B.HOME[race])); K.Fit(c.city, CARD_W - 14, 9)
    c:SetScript("OnClick", function() HSQ.PlaySound(856); War:ChooseRace(race) end)
    c:SetScript("OnEnter", function(self) self.over = true; self.frame:Tone("bright") end)
    c:SetScript("OnLeave", function(self) self.over = nil; self.frame:Tone(self.on and "bright" or "brass") end)
    -- (as large as the card allows: a dwarf is wide, an elf is tall)
    local fit = HSQ.BannersData.UNITS[race].foot
    c.size = math.min((CARD_W - 16) / fit.w, 176 / fit.h)
    s.cards[i] = c
  end
  s.rules = K.Button(s, 236, 48, "stone", L["War rules"], function() War:Overlay("rules") end, 16)
  s.start = K.Button(s, 350, 60, "crimson", "", function() War:Begin() end, 21)
  s.invite = K.Button(s, 236, 48, "stone", L["Invite guildmates"], function() B:AskAround(); War:Overlay("invite") end, 16)
  s.start:SetPoint("BOTTOM", 0, 24)
  s.rules:SetPoint("RIGHT", s.start, "LEFT", -22, 0)
  s.invite:SetPoint("LEFT", s.start, "RIGHT", 22, 0)
  s.back = K.Button(s, 200, 40, "gold", L["Back to your war"], function() War:Open("war") end)
  s.back:SetPoint("BOTTOMRIGHT", -24, 34)
end

function War:SetupTick(dt) self.setup.stage:Tick(dt) end

function War:ChooseRace(race)
  local d = B:Draft()
  -- an army that somebody else had changes places with mine
  local mine = d.races[1]
  for i = 2, #d.races do if B.HOME[d.races[i]] == B.HOME[race] then d.races[i] = mine end end
  d.races[1] = race
  if not B.OnMap(race, d.map) then d.map = "world" end
  B:SetDraft(d)
  self:SetupRefresh()
end

function War:SetupRefresh()
  local s = self.setup
  if not s then return end
  local d = B:Draft()
  s.line:SetText(summary(d))
  HSQ.Skin:FitPlate(s.picture, War.PlacePicture(B.HOME[d.races[1]]), War.WIDE - 4, 690)
  for _, c in ipairs(s.cards) do
    c.on = c.race == d.races[1]
    local y = CARD_Y - (c.on and 18 or 0) - 58
    c:ClearAllPoints()
    c:SetPoint("TOPLEFT", c.x, -y)
    c.frame:Tone((c.on or c.over) and "bright" or "brass")
    c.glow:SetShown(c.on)
    s.stage:Put(c.race, { race = c.race, kind = "soldier", x = c.x + CARD_W / 2, y = y + CARD_H - 88, size = c.size })
  end
  s.start:SetLabel(B:Waiting() and L["Start a new war"] or L["Start the war"])
  s.back:SetShown(B:Waiting())
end

function War:Begin()
  local function go()
    local g, why = B:Start(B:Draft())
    if not g then HSQ:Print(L["This war cannot start:"] .. " " .. tostring(why)) return end
    War.onGame = nil
    War:ShowWar()
  end
  if B:Waiting() then
    HSQ.Widgets.Confirm("HEARTHSQUARE_WAR_NEW", L["You have a war that is not over. Start a new one in its place?"], function() B:GiveUp(); go() end)
  else go() end
end

---------------------------------------------------------------------------
-- The sheets that lie over the window
---------------------------------------------------------------------------
local make = {}
War.sheetMakers = make -- (the separate addon adds the match finder to one of them)
function War:Overlay(name, info)
  if name == "" then name = nil end
  self.over = name
  self.sheets = self.sheets or {}
  for key, sheet in pairs(self.sheets) do if key ~= name then sheet:Hide() end end
  if not self.shadow then
    if not name then return end
    local sh = CreateFrame("Button", nil, self.frame)
    sh:SetPoint("TOPLEFT", 0, -58); sh:SetPoint("BOTTOMRIGHT")
    sh:SetFrameLevel(self.frame:GetFrameLevel() + 60)
    K.Fill(sh, "dark", 0.72):SetAllPoints()
    -- a click beside the sheet closes it, when nothing waits for an answer on it
    sh:SetScript("OnClick", function() if War.over ~= "invited" and War.over ~= "result" then War:Overlay(nil) end end)
    self.shadow = sh
  end
  self.shadow:SetShown(name ~= nil)
  if not name then return end
  local sheet = self.sheets[name]
  if not sheet then
    sheet = make[name](self.shadow)
    self.sheets[name] = sheet
  end
  sheet:Show()
  sheet:Refresh(info)
end

local function sheet(parent, w, h, title)
  local p = K.Paper(parent, title)
  p:SetSize(w, h)
  p:SetPoint("CENTER", 0, 10)
  p:EnableMouse(true)
  p.title.size = 32
  p.title:SetPoint("TOP", 0, -20)
  K.Fit(p.title, w - 80, 18)
  return p
end
local function label(p, x, y, text, w)
  local t = K.Text(p, 15, "red")
  t:SetPoint("TOPLEFT", x, y)
  t:SetText(text)
  if w then K.Fit(t, w, 10) end
  return t
end

---------------------------------------------------------------------------
-- War rules
---------------------------------------------------------------------------
function make.rules(parent)
  local p = sheet(parent, 1120, 670, L["War rules"])
  label(p, 40, -74, L["The way to play"])
  p.modes = {}
  for i, m in ipairs(B.MODES) do
    local b = K.Button(p, 270, 42, "stone", B.ModeName(m), function() p:Change("mode", m) end, 16)
    b:SetPoint("TOPLEFT", 40, -98 - (i - 1) * 50)
    b.mode = m
    p.modes[i] = b
  end
  p.about = K.Text(p, 15, "ink")
  p.about:SetPoint("TOPLEFT", 40, -362); p.about:SetWidth(270); p.about:SetHeight(170)
  p.about:SetWordWrap(true); p.about:SetJustifyV("TOP")
  local x = 360
  label(p, x, -74, L["The map"])
  p.maps = K.Choice(p, 720, 42, { { "world", B.MapName("world") }, { "1414", B.MapName("1414") }, { "1415", B.MapName("1415") } }, function(v) p:Change("map", v) end, 16)
  p.maps:SetPoint("TOPLEFT", x, -98)
  label(p, x, -160, L["How many armies"])
  p.seats = K.Choice(p, 330, 42, { { 2, "2" }, { 3, "3" }, { 4, "4" } }, function(v) p:Change("seats", v) end, 18)
  p.seats:SetPoint("TOPLEFT", x, -184)
  label(p, x, -248, L["Against"])
  local hint = K.Text(p, 13, "inkSoft", nil, "RIGHT")
  hint:SetPoint("TOPRIGHT", -40, -250); hint:SetText(L["Click an army to change it."])
  p.rivals = {}
  for i = 2, 4 do
    local r = CreateFrame("Frame", nil, p)
    r:SetSize(720, 46)
    r:SetPoint("TOPLEFT", x, -272 - (i - 2) * 56)
    r.fill = K.Fill(r, "wine"); r.fill:SetAllPoints()
    K.Fade(r, "HORIZONTAL", 0, 0.5, "dark", "BORDER"):SetAllPoints()
    K.Edge(r, "dark", 1)
    r.army = K.Button(r, 260, 36, "stone", "", function() p:NextArmy(i) end, 16)
    r.army:SetPoint("LEFT", 6, 0)
    r.level = K.Choice(r, 420, 36, { { "easy", L["Easy"] }, { "normal", L["Normal"] }, { "hard", L["Hard"] } }, function(v)
      local d = B:Draft(); d.levels[i] = v; B:SetDraft(d); p:Refresh()
    end)
    r.level:SetPoint("RIGHT", -8, 0)
    p.rivals[i] = r
  end
  p.defend = K.Tick(p, 720, L["I throw my own dice when I am attacked"], function(on) B:SetOpt("defend", on) end)
  p.defend:SetPoint("TOPLEFT", x, -450)
  p.note = K.Text(p, 14, "inkSoft")
  p.note:SetPoint("TOPLEFT", x, -484); p.note:SetWidth(720); p.note:SetHeight(60); p.note:SetWordWrap(true); p.note:SetJustifyV("TOP")
  p.note:SetText(L["The classic rules: up to three dice attack, two defend, a city defends with three. A tie goes to the defender. Take at least one land in your turn for a spoil; three spoils bring fresh armies."])
  p.start = K.Button(p, 320, 52, "crimson", L["Start the war"], function() War:Overlay(nil); War:Begin() end, 19)
  p.start:SetPoint("BOTTOMRIGHT", -40, 34)
  p.done = K.Button(p, 200, 44, "stone", L["Done"], function() War:Overlay(nil); War:SetupRefresh() end, 16)
  p.done:SetPoint("RIGHT", p.start, "LEFT", -16, 0)

  function p:Change(key, value)
    local d = B:Draft()
    d[key] = value
    if key == "map" and value ~= "world" then d.seats = math.min(d.seats, B.Seats(value)) end
    B:SetDraft(d)
    HSQ.PlaySound(856)
    self:Refresh()
  end
  -- the next army nobody else plays; its capital must lie on this map
  function p:NextArmy(i)
    local d = B:Draft()
    local at = 0
    for k, race in ipairs(B.RACES) do if race == d.races[i] then at = k end end
    for step = 1, #B.RACES do
      local race = B.RACES[(at + step - 1) % #B.RACES + 1]
      local try = { mode = d.mode, map = d.map, seats = d.seats, levels = d.levels, races = { unpack(d.races) } }
      try.races[i] = race
      local out = B.Repair(try)
      local same = out.races[i] == race
      for k = 1, #d.races do if k ~= i and out.races[k] ~= d.races[k] then same = false end end
      if same then B:SetDraft(out); break end
    end
    self:Refresh()
  end
  function p:Refresh()
    local d = B:Draft()
    for _, b in ipairs(self.modes) do b:SetLook(b.mode == d.mode and "gold" or "stone") end
    self.about:SetText(B.ModeText(d.mode, d.map, d.seats))
    self.maps:Pick(d.map); self.seats:Pick(d.seats)
    self.seats.buttons[3]:SetOn(B.Seats(d.map) >= 4, L["Only three capitals lie on this continent."])
    for i = 2, 4 do
      local r, race = self.rivals[i], d.races[i]
      r:SetShown(race ~= nil)
      if race then
        local c = Board.COLOR[race]
        r.fill:SetColorTexture(c[1] * 0.62, c[2] * 0.62, c[3] * 0.62, 1) -- fixed color: the color of the army
        r.army:SetLabel(B.Army(race))
        r.level:Pick(d.levels[i])
      end
    end
    self.defend:Set(B:Opt("defend"))
    War:SetupRefresh()
  end
  return p
end

---------------------------------------------------------------------------
-- How to play
---------------------------------------------------------------------------
function make.howto(parent)
  local p = sheet(parent, 860, 560, L["How to play"])
  p.text = K.Text(p, 17, "ink")
  p.text:SetPoint("TOPLEFT", 50, -78); p.text:SetWidth(760); p.text:SetHeight(390)
  p.text:SetWordWrap(true); p.text:SetJustifyV("TOP")
  p.done = K.Button(p, 220, 48, "crimson", L["Done"], function() War:Overlay(nil) end, 17)
  p.done:SetPoint("BOTTOM", 0, 28)
  function p:Refresh()
    local text = table.concat(War.Rules(), "\n\n")
    self.text:SetText(text)
    -- (a longer language gets smaller letters)
    for size = 17, 12, -1 do
      self.text.size = size
      self.text:SetFont((self.text:GetFont()), size, "")
      local h = self.text.GetStringHeight and self.text:GetStringHeight()
      if type(h) ~= "number" or h <= 390 then break end
    end
  end
  return p
end

---------------------------------------------------------------------------
-- Inviting guildmates
---------------------------------------------------------------------------
local ROWS = 9
local WHYNOT_TEXT = {
  off = "Messages between players are off right now.", invites = "You switched off game invites in the settings.",
  fight = "Not during a fight. Try again when it is over.", instance = "Not inside a dungeon or a battleground.",
  guild = "You need a guild for this.", roster = "The guild list is still loading. Try again in a moment.",
  busy = "You already sit at a table.",
}
function make.invite(parent)
  local p = sheet(parent, 1080, 660, L["Invite guildmates"])
  p.people, p.turn, p.at = 2, 90, 0
  p.top = K.Text(p, 15, "ink", nil, "CENTER")
  p.top:SetPoint("TOP", 0, -64); p.top:SetWidth(960)
  local lx, rx = 40, 540
  p.l1 = label(p, lx, -104, L["How many players, with you"], 440)
  p.count = K.Choice(p, 440, 40, { { 2, "2" }, { 3, "3" }, { 4, "4" } }, function(v) p.people = v; p:Refresh() end, 18)
  p.count:SetPoint("TOPLEFT", lx, -128)
  p.l2 = label(p, lx, -184, L["Time for one turn"], 440)
  p.clock = K.Choice(p, 440, 40, { { 60, L["1 minute"] }, { 90, L["1.5 minutes"] }, { 180, L["3 minutes"] } }, function(v) p.turn = v end, 15)
  p.clock:SetPoint("TOPLEFT", lx, -208)
  label(p, lx, -266, L["The table"])
  p.seats = {}
  for i = 1, 4 do
    local r = CreateFrame("Frame", nil, p)
    r:SetSize(440, 48)
    r:SetPoint("TOPLEFT", lx, -290 - (i - 1) * 54)
    r.fill = K.Fill(r, "wine"); r.fill:SetAllPoints()
    K.Fade(r, "HORIZONTAL", 0, 0.5, "dark", "BORDER"):SetAllPoints()
    K.Edge(r, "dark", 1)
    r.name = K.Text(r, 16, "cream"); r.name:SetPoint("LEFT", 12, 0); r.name:SetPoint("RIGHT", -170, 0)
    r.state = K.Text(r, 14, "soft", nil, "RIGHT"); r.state:SetPoint("RIGHT", -12, 0); r.state:SetWidth(155)
    p.seats[i] = r
  end
  label(p, rx, -104, L["Guildmates online with Hearthsquare"], 500)
  p.rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Button", nil, p)
    r:SetSize(500, 42)
    r:SetPoint("TOPLEFT", rx, -128 - (i - 1) * 46)
    r.fill = K.Fill(r, "wine"); r.fill:SetAllPoints()
    K.Fade(r, "HORIZONTAL", 0, 0.5, "dark", "BORDER"):SetAllPoints()
    K.Fill(r, "bright", 0.14, "HIGHLIGHT"):SetAllPoints()
    r.name = K.Text(r, 15, "cream"); r.name:SetPoint("TOPLEFT", 10, -5)
    r.line = K.Text(r, 11, "soft"); r.line:SetPoint("BOTTOMLEFT", 10, 5)
    r.act = K.Text(r, 14, "gold", nil, "RIGHT"); r.act:SetPoint("RIGHT", -12, 0)
    r:SetScript("OnClick", function(self) p:Ask(self.who) end)
    p.rows[i] = r
  end
  p.none = K.Text(p, 15, "inkSoft", nil, "CENTER")
  p.none:SetPoint("TOPLEFT", rx, -180); p.none:SetWidth(500); p.none:SetWordWrap(true)
  p.none:SetText(L["Nobody of your guild with Hearthsquare is online right now. They need version 2.0 or later."])
  p:EnableMouseWheel(true)
  p:SetScript("OnMouseWheel", function(self, d) self.at = math.max(0, math.min(math.max(0, #(self.list or {}) - ROWS), self.at - d)); self:Refresh() end)
  p.leave = K.Button(p, 260, 46, "stone", "", function()
    if B.game and B.game.network then B:Leave() end
    War:Overlay(nil); War:ShowSetup()
  end, 16)
  p.leave:SetPoint("BOTTOMLEFT", lx, 32)
  p.said = K.Text(p, 14, "red", nil, "RIGHT")
  p.said:SetPoint("BOTTOMRIGHT", -40, 44); p.said:SetWidth(700)

  function p:Ask(name)
    if not name then return end
    self.said:SetText("")
    local g = B.game
    if not (g and g.network) then
      local d = B:Draft()
      if d.mode == "secret" then d.mode = "cities" end -- (no secrets between computers that check each other)
      local why
      g, why = B:Host(d, math.min(self.people, d.seats), self.turn)
      if not g then self.said:SetText(L[WHYNOT_TEXT[why] or WHYNOT_TEXT.off]); return end
    end
    local st, seat = B:Status(), nil
    for i = 2, st.count do
      local s = st.seats[i]
      if s and s.name == name then seat = i end
    end
    for i = 2, st.count do
      local s = st.seats[i]
      if not seat and not (s and s.name and (s.active or GetTime() < (s.expires or 0))) then seat = i end
    end
    if not seat then self.said:SetText(L["Every seat is taken or asked for."]); return end
    if B:Invite(name, seat) then self.said:SetText(fmt(L["Invite sent to %s. Waiting for an answer."], name))
    else self.said:SetText(fmt(L["%s cannot be reached right now."], name)) end
    HSQ.PlaySound(856)
    self:Refresh()
  end

  function p:Refresh()
    local g = B.game and B.game.network and B.game or nil
    local st = g and B:Status()
    local d = B:Draft()
    local mode = d.mode == "secret" and not g and "cities" or (g and g.mode or d.mode)
    local races = g and g.races or d.races
    self.people = math.min(self.people, #races)
    self.top:SetText(fmt(L["%s. Seats without a guildmate are played by the computer. Everybody rolls the same sealed dice."], B.ModeName(mode)))
    K.Fit(self.top, 980, 10)
    self.count:Pick(st and st.count or self.people)
    self.clock:Pick(st and st.turnSeconds or self.turn)
    for i, b in ipairs(self.count.buttons) do b:SetOn(not g and i + 1 <= #races, g and L["Close the table to change this."] or nil) end
    for _, b in ipairs(self.clock.buttons) do b:SetOn(not g, g and L["Close the table to change this."] or nil) end
    local people = st and st.count or self.people
    for i, r in ipairs(self.seats) do
      local race = races[i]
      r:SetShown(race ~= nil)
      if race then
        local c = Board.COLOR[race]
        r.fill:SetColorTexture(c[1] * 0.62, c[2] * 0.62, c[3] * 0.62, 1) -- fixed color: the color of the army
        local s = st and st.seats[i]
        local text = i == 1 and L["You"] or i > people and L["Computer"] or s and s.name or L["Free seat"]
        r.name:SetText(text .. ", " .. B.Army(race)); K.Fit(r.name, 250, 10)
        r.state:SetText(i == 1 and L["Table master"] or i > people and "" or s and s.active and L["Is here"]
          or s and s.name and (GetTime() < (s.expires or 0) and L["Asked"] or L["No answer"]) or L["Pick a guildmate"])
        K.Fit(r.state, 155, 9)
      end
    end
    local list = {}
    for _, x in ipairs(HSQ.Games:Players()) do if x.runs and (x.guild or B.open) then list[#list + 1] = x end end
    self.list = list
    self.at = math.max(0, math.min(self.at, #list - ROWS))
    self.none:SetShown(#list == 0)
    for i, r in ipairs(self.rows) do
      local x = list[i + self.at]
      r:SetShown(x ~= nil)
      r.who = x and x.name
      if x then
        local c = _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[x.class]
        if c then r.fill:SetColorTexture(c.r * 0.45, c.g * 0.45, c.b * 0.45, 1) else r.fill:SetColorTexture(K.Color("wine")) end -- fixed color: the class of the player
        r.name:SetText(x.name)
        r.line:SetText((x.level and fmt(L["Level %d"], x.level) or "") .. (x.zone and ", " .. x.zone or "") .. (x.tie and (x.level and ", " or "") .. x.tie or ""))
        r.act:SetText(L["Invite"])
      end
    end
    self.leave:SetLabel(g and L["Close the table"] or L["Back"])
  end
  return p
end

function War:LobbyRefresh()
  local s = self.sheets and self.sheets[self.over or ""]
  if s and s:IsShown() and (self.over == "invite" or self.over == "invited") then s:Refresh() end
end

---------------------------------------------------------------------------
-- An invite
---------------------------------------------------------------------------
function make.invited(parent)
  local p = sheet(parent, 640, 350, L["Call to war"])
  p.text = K.Text(p, 17, "ink", nil, "CENTER")
  p.text:SetPoint("TOP", 0, -80); p.text:SetWidth(560); p.text:SetHeight(130); p.text:SetWordWrap(true); p.text:SetJustifyV("MIDDLE")
  p.yes = K.Button(p, 250, 52, "crimson", L["Join the war"], function()
    local g, why = B:Accept()
    if g then War.onGame = nil; War:ShowWar()
    else HSQ:Print(L[WHYNOT_TEXT[why] or "This invite is not open any more."]); War:Overlay(nil) end
  end, 18)
  p.yes:SetPoint("BOTTOMRIGHT", p, "BOTTOM", -8, 34)
  p.no = K.Button(p, 250, 52, "stone", L["Not now"], function() B:Decline(); War:Overlay(nil) end, 18)
  p.no:SetPoint("BOTTOMLEFT", p, "BOTTOM", 8, 34)
  function p:Refresh()
    local name, seat, c = B:Invited()
    self.yes:SetOn(name ~= nil, L["This invite is not open any more."])
    if not name then self.text:SetText(L["This invite is not open any more."]) return end
    local text = fmt(L["%s calls you to war."], name) .. "\n\n" .. summary(c)
    if seat > 0 then text = text .. "\n" .. fmt(L["You lead the %s."], B.Army(c.races[seat])) end
    if B:Waiting() then text = text .. "\n" .. L["Your own war is kept and waits for you."] end
    self.text:SetText(text)
  end
  return p
end

---------------------------------------------------------------------------
-- Options
---------------------------------------------------------------------------
function make.options(parent)
  local p = sheet(parent, 600, 500, L["Options"])
  label(p, 50, -78, L["How fast the others move"])
  p.speed = K.Choice(p, 500, 40, { { "slow", L["Slow"] }, { "normal", L["Normal"] }, { "fast", L["Fast"] } }, function(v) B:SetOpt("speed", v) end, 16)
  p.speed:SetPoint("TOPLEFT", 50, -102)
  p.ticks = {}
  for i, d in ipairs({
    { "moves", L["Armies march and dice roll before your eyes"] },
    { "back", L["Come back by itself after a fight"] },
    { "tell", L["Tell the guild chat when a city falls in my guild wars"] },
  }) do
    local t = K.Tick(p, 500, d[2], function(on) B:SetOpt(d[1], on) end)
    t:SetPoint("TOPLEFT", 50, -160 - (i - 1) * 34)
    t.key = d[1]
    p.ticks[i] = t
  end
  p.size = K.Button(p, 245, 42, "stone", L["Size to fit the screen"], function() War:FitScreen() end)
  p.size:SetPoint("TOPLEFT", 50, -280)
  p.pause = K.Button(p, 245, 42, "stone", "", function() B:Pause(); p:Refresh() end)
  p.pause:SetPoint("TOPRIGHT", -50, -280)
  p.fresh = K.Button(p, 245, 42, "stone", L["Another war"], function() War:Overlay(nil); War:NewWar() end)
  p.fresh:SetPoint("TOPLEFT", 50, -332)
  p.give = K.Button(p, 245, 42, "stone", "", function() War:Overlay(nil); War:GiveUp() end)
  p.give:SetPoint("TOPRIGHT", -50, -332)
  p.done = K.Button(p, 220, 48, "crimson", L["Done"], function() War:Overlay(nil) end, 17)
  p.done:SetPoint("BOTTOM", 0, 32)
  function p:Refresh()
    local g = B.game
    self.speed:Pick(B:Opt("speed"))
    for _, t in ipairs(self.ticks) do t:Set(B:Opt(t.key)) end
    local st = g and g.network and B:Status()
    self.pause:SetShown(st ~= nil and st ~= false and g.host == true)
    self.pause:SetLabel(st and st.paused and L["Go on"] or L["Pause the war"])
    self.give:SetLabel(g and g.network and L["Leave the war"] or L["Give up"])
  end
  return p
end

function War:FitScreen()
  local char = HSQ.DB.char
  if type(char.games) == "table" then char.games.war = nil end
  local f = self.frame
  self:Scale(nil)
  f:ClearAllPoints()
  f:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
end

---------------------------------------------------------------------------
-- The result
---------------------------------------------------------------------------
function make.result(parent)
  local p = CreateFrame("Frame", nil, parent)
  p:SetSize(900, 620)
  p:SetPoint("CENTER", 0, 10)
  p:EnableMouse(true)
  p.back = p:CreateTexture(nil, "BACKGROUND", nil, -6)
  p.back:SetAllPoints()
  K.Fade(p, "VERTICAL", 0.97, 0.2, "dark", "BORDER"):SetAllPoints()
  p.stage = HSQ.BannersStage.New(p, 900, 620, p:GetFrameLevel() + 2)
  p:SetScript("OnUpdate", function(self, dt) self.stage:Tick(tonumber(dt) or 0) end)
  local top = CreateFrame("Frame", nil, p)
  top:SetAllPoints(); top:SetFrameLevel(p:GetFrameLevel() + 6)
  K.Frame(top)
  p.title = K.Text(top, 58, "gold", "title", "CENTER"); p.title:SetPoint("TOP", 0, -30)
  p.line = K.Text(top, 19, "cream", nil, "CENTER"); p.line:SetPoint("TOP", 0, -104)
  p.rows = {}
  for i = 1, 4 do
    local r = CreateFrame("Frame", nil, top)
    r:SetSize(620, 42); r:SetPoint("BOTTOM", 0, 284 - (i - 1) * 47)
    r.fill = K.Fill(r, "wine"); r.fill:SetAllPoints()
    K.Fade(r, "HORIZONTAL", 0, 0.5, "dark", "BORDER"):SetAllPoints()
    r.edge = K.Edge(r, "dark", 1)
    r.name = K.Text(r, 17, "cream"); r.name:SetPoint("LEFT", 14, 0); r.name:SetWidth(290)
    r.text = K.Text(r, 14, "soft", nil, "RIGHT"); r.text:SetPoint("RIGHT", -14, 0); r.text:SetWidth(300)
    p.rows[i] = r
  end
  p.again = K.Button(top, 250, 50, "crimson", L["New war"], function() War:Overlay(nil); War:NewWar() end, 18)
  p.again:SetPoint("BOTTOMRIGHT", top, "BOTTOM", -8, 28)
  p.look = K.Button(top, 250, 50, "stone", L["Look at the map"], function() War:Overlay(nil) end, 18)
  p.look:SetPoint("BOTTOMLEFT", top, "BOTTOM", 8, 28)
  function p:Refresh()
    local g = B.game
    local s = g and g.view(1)
    if not s or not s.result then return end
    local me = g.localSeat or 1
    local res = s.result
    local won = B.Won(s, me)
    local winner = res.winner and res.winner > 0 and res.winner or nil
    self.title:SetText(won and L["Victory!"] or winner and me > 0 and L["Defeat"] or L["The war is over"])
    K.Fit(self.title, 820, 26)
    local text = winner and fmt(L["Winner: %s, in round %d."], B.Who(winner), s.round) or fmt(L["Nobody won. The war ended in round %d."], s.round)
    if res.team then text = (res.team == "horde" and L["The Horde wins the war."] or L["The Alliance wins the war."]) end
    self.line:SetText(text); K.Fit(self.line, 820, 12)
    local race = g.races[winner or me] or g.races[1]
    HSQ.Skin:FitPlate(self.back, War.PlacePicture(B.HOME[race]), 900, 620)
    self.stage:Put("1", { race = race, kind = "soldier", x = 450, y = 300, size = 2.8 })
    self.stage:Put("2", { race = race, kind = "rider", x = 300, y = 294, size = 2.6 })
    self.stage:Put("3", { race = race, kind = "rider", x = 600, y = 294, size = 2.6, flip = true })
    local order = {}
    for i = 1, #g.races do order[i] = i end
    local sum = War.sum or {}
    local function rank(i)
      local e = sum[i] or { cities = 0, lands = 0, armies = 0 }
      return (i == winner and 1e9 or 0) + (s.scores and (s.scores[i] or 0) * 1e6 or e.cities * 1e6) + e.lands * 1e3 + math.min(999, e.armies)
    end
    table.sort(order, function(a, b) local x, y = rank(a), rank(b); if x ~= y then return x > y end return a < b end)
    for k, r in ipairs(self.rows) do
      local i = order[k]
      r:SetShown(i ~= nil)
      if i then
        local c, e = Board.COLOR[g.races[i]], sum[i] or { cities = 0, lands = 0, armies = 0 }
        r.fill:SetColorTexture(c[1] * 0.62, c[2] * 0.62, c[3] * 0.62, 1) -- fixed color: the color of the army
        r.edge:Tone(i == me and "bright" or "dark")
        r.name:SetText(k .. ".  " .. B.Who(i) .. (B.Who(i) ~= B.Army(g.races[i]) and ", " .. B.Army(g.races[i]) or "")); K.Fit(r.name, 290, 11)
        r.text:SetText(Util.Plural(e.cities, L["1 city"], L["%d cities"]) .. ", " .. Util.Plural(e.lands, L["1 land"], L["%d lands"]) .. ", " .. War.Armies(e.armies)
          .. (s.scores and ", " .. fmt(L["%d points"], s.scores[i] or 0) or ""))
        K.Fit(r.text, 300, 10)
      end
    end
    if won and not self.cheered then HSQ.PlaySound(50111) end
  end
  return p
end
