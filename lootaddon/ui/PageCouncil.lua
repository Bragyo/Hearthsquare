-- The loot council: who wants the item, the votes, and what the council says to each other.
-- The votes and the talk are the engine's (Loot/LootCouncil.lua); the loot master confirms.
local _, HSQ = ...
local F, K, L, Util, RL = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Win, Session, Items = HSQ.LootWindow, HSQ.Session, HSQ.Items
local function me() return HSQ.Members.me end
local DOTS = 7

-- The item in the middle of it: as the council sees it, or the loot master's own.
local function current()
  local item = HSQ.RaidLootCouncil:Current()
  if item then return item end
  if not RL:Active() then return nil end
  for _, d in ipairs(RL:Drops()) do
    local x = RL:Item(d)
    if x and x.style == "council" and (d.state == "roll" or d.state == "count" or d.state == "check") then return x end
  end
end

Win:Page("council", {
  events = { "LOOT_SESSION_CHANGED", "RAID_LOOT_CHANGED", "ATLAS_NAMES" },
  build = function(p)
    p.card = F.Card(p, 226, 196, 96, 70); p.card:SetPoint("TOPLEFT", 18, -66)
    p.card.state:SetWordWrap(true)
    local n = F.Box(p, 18, 272, 226, 292, L["Next"])
    p.next = n
    n.slims = {}
    for i = 1, 3 do n.slims[i] = F.Slim(n, 208, 42); n.slims[i]:SetPoint("TOPLEFT", 9, -F.HEAD - 8 - (i - 1) * 47) end
    n.text = F.Text(n, 13, "dim"); n.text:SetWordWrap(true); n.text:SetPoint("BOTTOMLEFT", 13, 14); n.text:SetPoint("RIGHT", -10, 0)
    local b = F.Box(p, 256, 66, 666, 498, L["Who wants it"])
    p.box = b
    p.list = F.List(b, 62, function(r)
      r.icon = F.Icon(r, 36); r.icon:SetPoint("LEFT", 12, 0)
      r.name = F.Text(r, 15); r.name:SetPoint("TOPLEFT", 60, -12); r.name:SetWidth(180)
      r.answer = F.Text(r, 13, "dim"); r.answer:SetPoint("BOTTOMLEFT", 60, 12); r.answer:SetWidth(180)
      r.facts = F.Text(r, 13, "dim"); r.facts:SetPoint("TOPLEFT", 250, -12); r.facts:SetPoint("RIGHT", -210, 0)
      r.note = F.Text(r, 13, "soft"); r.note:SetPoint("BOTTOMLEFT", 250, 12); r.note:SetPoint("RIGHT", -210, 0)
      r.dots = {}
      for i = 1, DOTS do
        local t = r:CreateTexture(nil, "ARTWORK"); t:SetTexture(F.OWN .. "Loot\\disc"); t:SetSize(12, 12); t:SetPoint("LEFT", r, "RIGHT", -204 + (i - 1) * 15, 0)
        r.dots[i] = t
      end
      r.votes = F.Text(r, 18, "light", "RIGHT", true); r.votes:SetPoint("RIGHT", -110, 0)
      r.vote = F.Pill(r, L["Vote"], function()
        if r.data and p.item then Win:Say(RL:CastVote(p.item.i, r.data.name)); Win:Refresh() end
      end, false, 88); r.vote:SetPoint("RIGHT", -12, 0)
      r:SetScript("OnClick", function(self)
        local d = p.item and RL:Active() and RL:DropOf(p.item)
        if d and d.state == "check" and self.data then Win:Say(RL:Pick(d.k, self.data.name)); Win:Refresh() end
      end)
      K.Tip(r)
    end, function(r, x)
      local item = p.item
      local worn = x.worn and x.worn[1]
      r.icon:SetShown(worn ~= nil); if worn then r.icon:Put({ id = worn }) end
      r.name:SetText(F.Name(x.name)); r.answer:SetText(RL.AnswerText(x))
      local facts = { x.won == 0 and L["Nothing won yet"] or Util.Plural(x.won or 0, L["Won 1 item"], L["Won %d items"]) }
      if x.att then facts[#facts + 1] = string.format(L["raids %d%%"], x.att) end
      if x.eq then facts[#facts + 1] = string.format(L["wears %d"], x.eq) end
      r.facts:SetText(table.concat(facts, ", ")); r.note:SetText(x.note and x.note ~= "" and "\"" .. x.note .. "\"" or "")
      local _, all = RL:Voted(item)
      local hidden = x.votes == nil
      for i, t in ipairs(r.dots) do
        t:SetShown(not hidden and all <= DOTS and i <= all)
        t:SetVertexColor(F.Rgb(not hidden and i <= x.votes and "gold" or "low")) -- fixed color: this window's palette
      end
      r.votes:SetText(hidden and "?" or all > DOTS and tostring(x.votes) or ""); r.votes:Tone(hidden and "off" or "light")
      local on = not item.awarded and RL:OnCouncil()
      r.vote:SetShown(on)
      local mine = item.myVote == x.name
      if on then
        r.vote:SetLabel(mine and L["My vote"] or L["Vote"]); r.vote:SetGold(mine)
        r.vote:SetUsable(x.name ~= me() or Session.current and Session.current.selfVote, L["You cannot vote for yourself in this raid."])
      end
      r:SetMine(x.name == p.winner or not p.winner and mine)
      -- pointed at: all of it, and who voted
      local tip = { RL.AnswerText(x), table.concat(facts, ", ") }
      if x.note and x.note ~= "" then tip[#tip + 1] = "\"" .. x.note .. "\"" end
      for _, id in ipairs(x.worn or {}) do tip[#tip + 1] = string.format(L["Wears %s"], Items.Name(id) or string.format(L["Item %d"], id)) end
      local who = RL:VotersFor(item, x.name)
      if who and #who > 0 then tip[#tip + 1] = string.format(L["Votes from %s"], table.concat(who, ", ")) end
      K.Tip(r, x.name, table.concat(tip, "\n"))
    end)
    p.list:SetPoint("TOPLEFT", 2, -F.HEAD - 1); p.list:SetPoint("BOTTOMRIGHT", -2, 160)
    p.none = F.Empty(b, 440)
    local t = CreateFrame("Frame", nil, b); t:SetPoint("BOTTOMLEFT"); t:SetPoint("BOTTOMRIGHT"); t:SetHeight(158)
    p.talk = t
    local line = F.Line(t); line:SetPoint("TOPLEFT", 1, 0); line:SetPoint("TOPRIGHT", -1, 0)
    t.head = F.Text(t, 14.5, "gold", "LEFT", true); t.head:SetPoint("TOPLEFT", 13, -10); t.head:SetText(L["Said to the council"])
    t.lines = {}
    for i = 1, 3 do t.lines[i] = F.Text(t, 14, "dfe8df"); t.lines[i]:SetPoint("TOPLEFT", 13, -34 - (i - 1) * 21); t.lines[i]:SetPoint("RIGHT", -12, 0) end
    t.say = F.Input(t, 300, L["Say something to the council"], nil, function(text) if RL:CouncilTalk(text) then t.say.edit:SetText("") end end)
    t.say.edit:SetMaxLetters(RL.TALK_LEN)
    p.win = F.Pill(t, "", function()
      local d = p.item and RL:Active() and RL:DropOf(p.item)
      if not d then return end
      if d.state == "roll" then Win:Say(RL:FinishRolls(d.k)) elseif p.tie then Win:Say(RL:RollOff(d.k)) else Win:Say(RL:ConfirmWinner(d.k)) end
      Win:Refresh()
    end, true); p.win:SetPoint("BOTTOMRIGHT", -12, 12)
    p.why = F.Pick(t, 170, function()
      local o = {}
      for _, x in ipairs({ L["Best in slot"], L["Biggest upgrade"], L["Long without loot"], L["Tank first"], L["Set piece"] }) do o[#o + 1] = { value = x, label = x } end
      o[#o + 1] = { value = "", label = L["No reason"] }
      return o
    end, function(x)
      local d = p.item and RL:DropOf(p.item)
      if d then RL:SetReason(d.k, x) end
      Win:Refresh()
    end)
    p.members = F.Pill(p, L["Members"], function() HSQ.RaidLootCouncil:ShowPick() end)
    p.raid = F.Pill(p, L["See the rolls"], function()
      local d = p.item and RL:DropOf(p.item)
      if d then Win:Open("tonight", { k = d.k }) end
    end)
  end,
  refresh = function(p)
    local item = current()
    local run, s = RL:Active() and RL.run or nil, Session.current
    local council = run and RL:UsesCouncil(run) and run.council or s and s.council or nil
    local n = council and Util.Count(council) or 0
    Win:Scene(Win:Painting(Win:Raid(), run and run.zone))
    p.item, p.winner, p.tie = item, nil, nil
    local d = item and run and RL:DropOf(item) or nil
    if d and d.state == "check" then
      local win, _, tie = RL:Proposed(d)
      p.winner, p.tie = win and not tie and win.name or nil, tie
    end
    p.members:SetShown(run ~= nil and RL:UsesCouncil(run)); p.raid:SetShown(d ~= nil)
    Win:Head(L["Loot council"], n > 0 and Util.Plural(n, L["1 member votes"], L["%d members vote"]) .. ", " .. L["the loot master decides"] or L["The council votes, the loot master decides"], { p.members, p.raid })
    local wide = item == nil and not (run and RL:UsesCouncil(run)) -- (nothing to vote on: one box)
    p.card:SetShown(item ~= nil); p.next:SetShown(not wide); p.next:SetPoint("TOPLEFT", 18, item and -272 or -66); p.next:SetHeight(item and 292 or 498)
    p.box:SetPoint("TOPLEFT", wide and 18 or 256, -66); p.box:SetWidth(wide and 904 or 666)
    local rows = item and RL:CouncilRows(item) or {}
    if item then
      local voted, all = RL:Voted(item)
      p.card:Put({ item = { id = item.id, link = item.link }, sub = item.boss or "", state = item.awarded and string.format(L["Goes to %s"], F.Name(item.awarded.to)) or string.format(L["%d of %d voted"], voted, all), gold = not item.awarded })
    end
    p.list:SetData(rows) -- (also when the vote is over: its list draws again by itself when the box changes size)
    p.list:SetShown(item ~= nil)
    p.box:SetHead(L["Who wants it"], item and Util.Plural(#rows, L["1 player wants it"], L["%d players want it"]) or "")
    p.none:SetShown(#rows == 0)
    p.none:SetText(item and L["Nobody has rolled for it yet."] or L["No loot council is voting right now."] .. "\n\n" .. L["When the raid's loot goes to a council, every item shows here with who wants it, what they wear and what they have won. Everybody on the council votes, and the loot master confirms."])
    -- what comes after it
    local wait = {}
    for _, x in ipairs(run and RL:UsesCouncil(run) and RL:Drops({ wait = true }) or {}) do wait[#wait + 1] = x end
    p.next:SetHead(L["Next"], #wait > 0 and tostring(#wait) or "")
    for i, slim in ipairs(p.next.slims) do
      local x = wait[i]
      slim:SetShown(x ~= nil)
      if x then slim:Put({ item = RL:Facts(x), sub = x.boss or L["In your bags"], onClick = function() Win:Open("tonight", { k = x.k }) end }) end
    end
    p.next.text:SetText(s and s.votes == "secret" and L["Votes stay hidden until the loot master closes them."] or s and s.votes == "public" and L["Everybody in the raid can see these votes."] or L["Only the council sees the votes."])
    p.next.text:SetShown(council ~= nil)
    -- the talk, and the last word
    local talks = item ~= nil and RL:OnCouncil()
    p.talk:SetShown(item ~= nil)
    p.talk.head:SetShown(talks); p.talk.say:SetShown(talks)
    local talk = s and s.talk or {}
    for i, t in ipairs(p.talk.lines) do
      local x = talks and talk[#talk - math.min(#talk, 3) + i] or nil
      t:SetText(x and F.Name(x.who) .. ": " .. x.text or i == 1 and talks and F.Hex("off", L["Nobody has said anything yet. Only the council reads it."]) or "")
    end
    local can = d ~= nil and (d.state == "roll" or d.state == "check" and (p.winner ~= nil or p.tie ~= nil))
    p.win:SetShown(can)
    if can then p.win:SetLabel(d.state == "roll" and L["Close the answers"] or p.tie and L["Roll off"] or string.format(L["%s wins"], p.winner)) end
    p.why:SetShown(can and p.winner ~= nil)
    local right = can and p.win:GetWidth() + 20 or 12
    if can and p.winner then
      local reason = RL:CouncilReason(d, p.winner)
      p.why:Set(reason or "", reason or L["Why they get it"]); p.why:ClearAllPoints(); p.why:SetPoint("BOTTOMRIGHT", -right, 13); right = right + 178
    end
    p.talk.say:ClearAllPoints(); p.talk.say:SetPoint("BOTTOMLEFT", 12, 13); p.talk.say:SetPoint("BOTTOMRIGHT", -right, 13)
  end,
})
