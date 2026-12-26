-- The Play tab of the Game Hall in the Hearthsquare look: Banners over Azeroth across the
-- top with living armies, the four other games as pictures, and under them what to do
-- next (the picked game, an invite, or the game that is on) beside who can play now.
-- (Classic keeps its own page: playTab in UI/GameHall.lua.)
local _, HSQ = ...
local GameHall, Games = HSQ.GameHall, HSQ.Games
local K, W, L, Util = HSQ.WarKit, HSQ.Widgets, HSQ.L, HSQ.Util
local P = GameHall.Page
local fmt = string.format
local GAP = 10

-- the lines under the names: what each game is
local LINES_TEXT = {
  deathroll = "Roll a 1 and you lose", checkers = "Jump and capture", chess = "Checkmate the king", party = "The whole party, in chat",
}
-- who stands on the picture: race, figure, where (part of the width, of the height), how large, looking left
local ARMY = {
  { "human", "machine", 0.575, 0.80, 0.80 }, { "nightelf", "rider", 0.665, 0.82, 1 }, { "human", "rider", 0.755, 0.95, 1 },
  { "undead", "rider", 0.925, 0.80, 1, true }, { "orc", "rider", 0.85, 0.96, 1.02, true }, { "tauren", "machine", 0.945, 0.98, 0.95, true },
}

---------------------------------------------------------------------------
-- The wide picture of the war game
---------------------------------------------------------------------------
local function hero(f)
  local h = CreateFrame("Frame", nil, f)
  K.Fill(h, "night"):SetAllPoints()
  local view = CreateFrame("Frame", nil, h)
  view:SetAllPoints()
  if view.SetClipsChildren then view:SetClipsChildren(true) end
  local land = CreateFrame("Frame", nil, view)
  land:SetSize(HSQ.BannersData.W, HSQ.BannersData.H)
  local drawn = HSQ.BannersBoard.DrawMap(land)
  if drawn == 0 then
    local t = view:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints()
    h.painting = t
  end
  local over = CreateFrame("Frame", nil, h)
  over:SetAllPoints()
  over:SetFrameLevel(h:GetFrameLevel() + 3)
  local dark = K.Fade(over, "HORIZONTAL", 0.97, 0, "dark", "BACKGROUND")
  dark:SetPoint("TOPLEFT"); dark:SetPoint("BOTTOMLEFT")
  local foot = K.Fade(over, "VERTICAL", 0.55, 0, "dark", "BACKGROUND", 1)
  foot:SetPoint("BOTTOMLEFT"); foot:SetPoint("BOTTOMRIGHT")
  h.stage = HSQ.BannersStage.New(h, 600, 200, h:GetFrameLevel() + 5)
  local top = CreateFrame("Frame", nil, h)
  top:SetAllPoints()
  top:SetFrameLevel(h:GetFrameLevel() + 9)
  K.Frame(top)
  h.small = K.Text(top, 13, "gold")
  h.title = K.Text(top, 40, "gold", "title")
  h.line = K.Text(top, 15, "cream")
  h.play = K.Button(top, 150, 36, "crimson", "", function() HSQ.BannersWar:Open() end, 16)
  h.invite = K.Button(top, 150, 36, "stone", L["Invite guildmates"], function() HSQ.BannersWar:Open("invite") end, 14)
  h.how = K.Button(top, 110, 36, "stone", L["How to play"], function() HSQ.BannersWar:HowTo() end, 14)
  h.small:SetText(L["The war game"])

  function h:Layout(w, high)
    self:SetSize(w, high)
    local s = high / 312 -- (the picture was drawn at this height)
    local k = math.max(w / 660, high / 300)
    land:SetScale(k)
    land:ClearAllPoints()
    land:SetPoint("TOPLEFT", view, "TOPLEFT", -(1062 - w / k), 268) -- the Eastern Kingdoms lie behind the armies
    if self.painting then HSQ.Skin:FitPlate(self.painting, HSQ.BannersWar.PlacePicture(1429), w, high) end
    dark:SetWidth(w * 0.62); foot:SetHeight(high * 0.45)
    local left = math.max(18, 40 * s)
    local room = w * 0.52 - left
    local bh = math.max(28, math.floor(48 * s))
    self.small:ClearAllPoints(); self.small:SetPoint("TOPLEFT", left, -math.max(10, 28 * s))
    self.title.size = math.max(24, math.floor(76 * s))
    self.title:SetText(L["Banners over Azeroth"])
    K.Fit(self.title, room, 18)
    self.title:ClearAllPoints(); self.title:SetPoint("TOPLEFT", left, -(math.max(10, 28 * s) + 17))
    self.line:ClearAllPoints(); self.line:SetPoint("BOTTOMLEFT", left, math.max(12, 24 * s) + bh + math.max(8, 14 * s))
    self.line.size = math.max(13, math.floor(17 * s)); K.Fit(self.line, room, 10)
    local bw = math.min(210, (room - 16) / 3)
    for i, b in ipairs({ self.play, self.invite, self.how }) do
      b:SetSize(bw, bh)
      b:ClearAllPoints()
      b:SetPoint("BOTTOMLEFT", left + (i - 1) * (bw + 8), math.max(12, 24 * s))
      b:SetLabel(b.label)
    end
    self.stage:Resize(w, high)
    for i, a in ipairs(ARMY) do
      self.stage:Put("a" .. i, { race = a[1], kind = a[2], x = w * a[3], y = high * a[4], size = high * 0.0128 * a[5] * (w / high < 4 and 0.92 or 1), flip = a[6] })
    end
  end

  function h:Refresh()
    local B = HSQ.Banners
    local from = B:Invited()
    local g = B.game
    local text, button = L["Raise an army, take four capitals, hold them."], L["Play"]
    if from and not (g and g.network) then
      text, button = fmt(L["%s calls you to war."], from), L["Answer"]
    elseif g and g.network then
      local s = g.view(1)
      text = B:Status() and B:Status().state == "hosting" and L["Your table waits for its players."]
        or s.phase == "finished" and L["The war is over"] or s.seat == g.localSeat and L["Your guild war: it is your turn."] or L["Your guild war goes on."]
      button = L["To the war"]
    elseif B:Waiting() then
      text, button = L["Your war waits for you."], L["Go on"]
    end
    self.line:SetText(text); self.play:SetLabel(button)
  end
  h:SetScript("OnUpdate", function(self, dt) self.stage:Tick(tonumber(dt) or 0) end)
  h.play.label = L["Play"]
  return h
end

---------------------------------------------------------------------------
-- One game as a picture
---------------------------------------------------------------------------
local function picture(f, id, name, onClick)
  local c = CreateFrame("Button", nil, f)
  c.id = id
  K.Fill(c, "wine"):SetAllPoints()
  c.art = c:CreateTexture(nil, "BORDER")
  c.art:SetPoint("TOPLEFT"); c.art:SetPoint("TOPRIGHT")
  local shade = K.Fade(c, "VERTICAL", 0.55, 0, "dark", "ARTWORK")
  shade:SetPoint("BOTTOMLEFT"); shade:SetPoint("BOTTOMRIGHT")
  local over = CreateFrame("Frame", nil, c)
  over:SetAllPoints()
  c.rule = K.Fill(over, "brass", 1, "ARTWORK")
  c.rule:SetPoint("LEFT"); c.rule:SetPoint("RIGHT"); c.rule:SetHeight(2)
  c.edge = K.Frame(over)
  c.glow = K.Edge(over, "bright", 3, 4, "BACKGROUND")
  c.name = K.Text(over, 24, "gold", "title", "CENTER")
  c.line = K.Text(over, 13, "cream", nil, "CENTER")
  c.name:SetText(name)
  c.line:SetText(L[LINES_TEXT[id] or ""] or "")
  c.flag = CreateFrame("Frame", nil, over)
  c.flag:SetPoint("TOPRIGHT", -8, -8)
  K.Fill(c.flag, "wine"):SetAllPoints(); K.Edge(c.flag, "brass", 1)
  c.flag.text = K.Text(c.flag, 12, "cream", nil, "CENTER")
  c.flag.text:SetPoint("CENTER"); c.flag.text:SetText(L["Picked"])
  c.flag:SetSize(math.max(54, (c.flag.text:GetStringWidth() or 40) + 16), 21)
  c:SetScript("OnClick", function() HSQ.PlaySound(856); onClick(id) end)
  c:SetScript("OnEnter", function(self) self.edge:Tone("bright") end)
  c:SetScript("OnLeave", function(self) self.edge:Tone(self.on and "bright" or "brass") end)
  function c:Layout(w, h)
    self:SetSize(w, h)
    local plate = math.max(40, math.floor(h * 0.34))
    self.art:SetHeight(h - plate); shade:SetHeight(plate)
    HSQ.Skin:FitPlate(self.art, K.Art("game-" .. self.id), w, h - plate)
    self.rule:ClearAllPoints()
    self.rule:SetPoint("BOTTOMLEFT", 0, plate); self.rule:SetPoint("BOTTOMRIGHT", 0, plate)
    self.name.size = math.max(16, math.min(26, math.floor(plate * 0.40)))
    K.Fit(self.name, w - 16, 11)
    self.line.size = math.max(11, math.min(15, math.floor(plate * 0.24))); K.Fit(self.line, w - 12, 8)
    self.name:ClearAllPoints(); self.name:SetPoint("CENTER", self, "BOTTOM", 0, plate * 0.66)
    self.line:ClearAllPoints(); self.line:SetPoint("CENTER", self, "BOTTOM", 0, plate * 0.26)
  end
  function c:Pick(on)
    self.on = on
    self.edge:Tone(on and "bright" or "brass")
    self.glow:SetShown(on); self.flag:SetShown(on)
  end
  return c
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local LEVELS_TEXT = {
  { "easy", "Easy" }, { "normal", "Normal" }, { "hard", "Hard" },
}

function GameHall.HallPlay(f)
  local char = HSQ.DB.char
  if type(char.games) ~= "table" then char.games = {} end
  local kept = char.games
  local picked = { game = (Games.GAMES[kept.picked] or kept.picked == "party") and kept.picked or Games.ORDER[1], start = 1000,
    level = Games.LEVELS[kept.level] and kept.level or "normal" }
  f.picked = picked
  local putAway = {} -- invites the player looked past for now

  local banners = hero(f)
  local cards = {}
  local function pick(id)
    picked.game = id
    kept.picked = id
    GameHall.status = nil
    for _, i in ipairs(Games:Invites()) do putAway[i.id] = true end
    f:Refresh()
  end
  for _, id in ipairs(Games.ORDER) do cards[#cards + 1] = picture(f, id, P.gameName(id), pick) end
  cards[#cards + 1] = picture(f, "party", L["Party Deathroll"], pick)

  -- what to do next
  local now = W.Card(f, " ")
  local b = now.body
  local text = K.Text(b, 14, "ink", nil, "CENTER")
  text:SetWordWrap(true)
  text:SetJustifyV("MIDDLE")
  local label = K.Text(b, 14, "red")
  local levels = {}
  for i, x in ipairs(LEVELS_TEXT) do levels[i] = { x[1], L[x[2]] } end
  local level = K.Choice(b, 300, 30, levels, function(v) picked.level = v; kept.level = v end, 13)
  local starts = {}
  for _, n in ipairs(HSQ.Deathroll and HSQ.Deathroll.STARTS or { 1000 }) do starts[#starts + 1] = { n, P.num(n), L["The first roll is from 1 to this number."] } end
  local start = K.Choice(b, 300, 30, starts, function(v) picked.start = v end, 13)
  local main = K.Button(b, 180, 36, "crimson", "", function() if f.main then f.main() end end, 15)
  local second = K.Button(b, 180, 36, "stone", "", function() if f.second then f.second() end end, 15)
  f.mainButton, f.secondButton, f.level, f.start = main, second, level, start

  -- who can play
  local who = W.Card(f, " ")
  local wb = who.body
  local search = W.SearchBox(wb, 200, L["Search players"], function() f:Refresh() end)
  search:SetPoint("TOPLEFT", 0, 0); search:SetPoint("TOPRIGHT", 0, 0)
  local list = W.RichList(wb, 40)
  list.rightWidth = 110
  list:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -6)
  list:SetPoint("BOTTOMRIGHT", 0, 6)
  f.list, f.search = list, search

  HSQ.Help:Anchor("games.play.how", now)
  HSQ.Help:Anchor("games.play.banners", banners)
  HSQ.Help:Anchor("games.play.game", cards[1], cards[#Games.ORDER])
  HSQ.Help:Anchor("games.play.players", list)
  HSQ.Help:Anchor("games.play.invite", second)
  HSQ.Help:Anchor("games.play.computer", main)
  HSQ.Help:Anchor("games.play.invites", who)
  HSQ.Help:Anchor("games.play.mine", now)
  HSQ.Help:Anchor("games.play.party", cards[#cards])

  local function layout()
    local w, h = P.size(f)
    if not w then return end
    local top = math.floor(math.max(136, math.min(300, h * 0.355)))
    local mid = math.floor(math.max(104, math.min(210, h * 0.255)))
    banners:ClearAllPoints(); banners:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    banners:Layout(w, top)
    local each = (w - (#cards - 1) * GAP) / #cards
    for i, c in ipairs(cards) do
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", f, "TOPLEFT", (i - 1) * (each + GAP), -(top + GAP))
      c:Layout(each, mid)
    end
    local y = top + mid + 2 * GAP
    local left = math.floor((w - GAP) * 0.42)
    P.place(now, f, 0, y, left, h - y)
    P.place(who, f, left + GAP, y, w - left - GAP, h - y)
    -- inside the left sheet, from its foot up: buttons, the choice, the words
    local bw, bh = b:GetWidth(), b:GetHeight()
    if type(bw) ~= "number" or type(bh) ~= "number" then return end
    local tall = bh > 130
    local btn = tall and 42 or 32
    local foot = tall and 12 or 4
    f.wide = bw
    for _, x in ipairs({ main, second }) do x:SetHeight(btn) end
    main:ClearAllPoints(); second:ClearAllPoints()
    main:SetPoint("BOTTOMLEFT", 4, foot); second:SetPoint("BOTTOMRIGHT", -4, foot)
    local line = foot + btn + (tall and 14 or 6)
    label:ClearAllPoints(); label:SetPoint("LEFT", b, "BOTTOMLEFT", 6, line + 15); label:SetWidth(bw * 0.32)
    for _, x in ipairs({ level, start }) do x:ClearAllPoints(); x:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, line) end
    f.words = function(choice)
      text:ClearAllPoints()
      text:SetPoint("TOPLEFT", 6, 0)
      text:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, choice and line + 32 or line)
      -- (the choice takes what the label leaves)
      for _, x in ipairs({ level, start }) do
        local cw = bw * 0.64
        x:SetWidth(cw)
        local one = (cw - (#x.buttons - 1) * 6) / #x.buttons
        for i, btn2 in ipairs(x.buttons) do
          btn2:SetWidth(one); btn2:ClearAllPoints(); btn2:SetPoint("LEFT", (i - 1) * (one + 6), 0); btn2:SetLabel(btn2.label)
        end
      end
    end
    P.fitEmpty(list, w - left - GAP - 24, true)
  end
  f:SetScript("OnSizeChanged", function() layout(); f:Refresh() end)

  -- { title, text, choice = "level"|"start", main = { label, fn, why it is off }, second = ... }
  local function show(d)
    now:SetTitle(d.title)
    if f.words then f.words(d.choice) end
    text:SetText(d.text or "")
    label:SetShown(d.choice ~= nil)
    label:SetText(d.choice == "level" and L["Computer"] or L["Starting number"])
    K.Fit(label, (f.wide or 300) * 0.32, 9)
    level:SetShown(d.choice == "level"); start:SetShown(d.choice == "start")
    level:Pick(picked.level); start:Pick(picked.start)
    for i, x in ipairs({ main, second }) do
      local e = i == 1 and d.main or i == 2 and d.second or nil
      x:SetShown(e ~= nil)
      f[i == 1 and "main" or "second"] = e and e[2]
      if e then
        x:SetWidth(((f.wide or 380) - 16) / (d.main and d.second and 2 or 1))
        x:SetLabel(e[1])
        x:SetOn(e[3] == nil, e[3])
        x.tip, x.tipBody = e.tip and e[1] or nil, e.tip
      end
    end
  end

  function f:Refresh()
    layout()
    banners:Refresh()
    local me = Games.me
    local t, out = Games:Table(), Games:Outgoing()
    local invites = Games:Invites()
    -- sent here from a player menu ("Challenge to a game"): that player is the opponent
    local want = GameHall.wanted
    if want then
      GameHall.wanted = nil
      picked.name = want
      if picked.game == "party" then picked.game = Games.ORDER[1] end
      GameHall.status = nil
      local listed = false
      for _, p in ipairs(Games:Players()) do if p.name == want and p.runs then listed = true end end
      if not listed and search.SetText then search:SetText(want) end
    end
    for _, c in ipairs(cards) do c:Pick(c.id == picked.game) end

    -- invites first, then who can be invited: those seen with Hearthsquare; a search finds anyone online
    local find = Util.Trim(search:GetText() or ""):lower()
    local rows, there, runners = {}, false, 0
    local warFrom, _, warDraft = HSQ.Banners:Invited()
    if warFrom then
      rows[#rows + 1] = P.person({ title = warFrom, line = L["Calls you to war"] .. (warDraft and ", " .. HSQ.Banners.ModeName(warDraft.mode) or ""),
        right = L["Answer"], selected = true, onClick = function() HSQ.BannersWar:Open() end }, warFrom)
    end
    local asked
    for _, i in ipairs(invites) do
      local id = i.id
      if not putAway[id] and not asked then asked = i end
      rows[#rows + 1] = P.person({ title = i.from, line = fmt(L["Invites you to %s"], P.gameName(i.game)), right = L["Answer"], selected = asked == i,
        onClick = function() putAway = {}; for _, o in ipairs(Games:Invites()) do if o.id ~= id then putAway[o.id] = true end end; f:Refresh() end }, i.from)
    end
    for _, p in ipairs(Games:Players()) do
      if p.runs then runners = runners + 1 end
      local hit = find == "" or p.name:lower():find(find, 1, true) ~= nil
      if hit and (p.runs or find ~= "") then
        local rec = Games:Against(p.name)
        local parts = {}
        if type(p.level) == "number" then parts[#parts + 1] = fmt(L["Level %d"], p.level) end
        if p.zone then parts[#parts + 1] = p.zone elseif p.friend then parts[#parts + 1] = L["Friend"] end
        if not p.runs then parts[#parts + 1] = L["Hearthsquare not seen yet"] end
        if p.name == picked.name then there = true end
        local name = p.name
        rows[#rows + 1] = P.person({
          title = name, line = table.concat(parts, "  \194\183  "), right = rec.n > 0 and P.tally(rec) or L["First game"], selected = name == picked.name,
          tooltip = { title = name, body = p.runs and L["Click to pick this player as your opponent."]
            or L["Their Hearthsquare has not been heard from this session. You can still invite them."] },
          onClick = function()
            picked.name = picked.name ~= name and name or nil
            if picked.game == "party" then picked.game = Games.ORDER[1] end
            GameHall.status = nil
            f:Refresh()
          end,
        }, name, p.class)
      end
    end
    if not there then picked.name = nil end
    who:SetTitle(#invites > 0 and L["Invites"] or runners == 0 and L["Who can play now"] or Util.Plural(runners, L["1 player can play now"], L["%d players can play now"]))
    list.emptyText = find ~= "" and L["Nobody matches."] or L["Nobody with Hearthsquare is online right now. Search a name to invite somebody else."]
    list:SetData(rows)
    P.fitEmpty(list, nil, true)

    -- what to do next
    local busy = t and L["Finish your game before starting another."] or nil
    if t then
      local opp = P.shown(Games:Opponent(t))
      local line = t.status == "sealing" and L["Sealing the dice"] or t.turn == me and L["Your turn"] or fmt(L["%s's turn"], opp)
      show({ title = L["Your game"], text = P.gameName(t.game) .. ", " .. fmt(L["against %s"], opp) .. "\n" .. line,
        main = { L["Open game"], function() GameHall:Open() end } })
    elseif asked then
      local line = P.gameName(asked.game)
      if asked.game == "deathroll" and asked.opt and asked.opt.n then line = line .. ", " .. fmt(L["from %s"], P.num(asked.opt.n)) end
      show({ title = L["Game invite"], text = fmt(L["%s invites you to a game of %s."], asked.from, line),
        main = { L["Accept"], function() Games:Accept(asked.id) end }, second = { L["Decline"], function() Games:Decline(asked.id) end } })
    elseif out then
      show({ title = P.gameName(out.game), text = fmt(L["Waiting for %s to answer."], out.to), main = { L["Cancel invite"], function() Games:CancelInvite() end } })
      main:SetLook("stone")
    elseif picked.game == "party" then
      local rec = HSQ.PartyRoll and HSQ.PartyRoll.Record and HSQ.PartyRoll:Record()
      local record = rec and rec.played > 0 and Util.Plural(rec.played, L["1 played"], L["%d played"]) .. ", " .. Util.Plural(rec.won, L["1 won"], L["%d won"])
        .. ", " .. Util.Plural(rec.out, L["1 knocked out"], L["%d knocked out"]) or L["Not played yet"]
      show({ title = L["Party Deathroll"], text = L["For your whole party or raid, on the game's own /roll."] .. " " .. L["Players without Hearthsquare can join in chat."] .. "\n" .. record,
        main = { L["Open"], function() if HSQ.PartyRollWindow then HSQ.PartyRollWindow:Open() end end } })
    else
      local game = Games.GAMES[picked.game]
      local reason
      if HSQ.Comm and not HSQ.Comm.enabled then reason = L["Messaging is turned off, so invites cannot be sent."]
      elseif picked.name == nil then
        reason = #rows == 0 and L["Nobody online has Hearthsquare yet. Search a name to invite anyone."] or L["Pick an opponent from the list."]
      end
      f.inviteReason = busy or reason
      show({ title = P.gameName(picked.game), text = GameHall.status or L["Play a guildmate or the computer."],
        choice = picked.game == "deathroll" and "start" or game and game.levels and "level" or nil,
        main = { L["Play the computer"], function()
          local ok, why = Games:PlayComputer(picked.game, { n = picked.start, level = game.levels and picked.level or nil })
          if not ok then GameHall.status = P.inviteProblem(why); f:Refresh() end
        end, busy, tip = L["Play a game on your own. It sends no messages, and it never counts for guild boards, titles or Crowns."] },
        second = { picked.name and fmt(L["Invite %s"], picked.name) or L["Invite a player"], function()
          if not picked.name then return end
          local ok, why = Games:Invite(picked.name, picked.game, { n = picked.start })
          if not ok then GameHall.status = P.inviteProblem(why, picked.name); f:Refresh() end
        end, f.inviteReason } })
    end
    if not out or t or asked then main:SetLook("crimson") end
  end
end
