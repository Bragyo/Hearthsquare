-- Rules: how the loot of a team is decided, line by line, in plain words; and, for those
-- who may, the editor. The rules and their check are the engine's (Loot/Charter.lua).
local _, HSQ = ...
local F, K, L, Util, RL = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot
local Win, Charter, Teams, Items = HSQ.LootWindow, HSQ.Charter, HSQ.Teams, HSQ.Items

local KIND_ICON = { any = "INV_Misc_Bag_10", reserved = "INV_Misc_Note_01", hard = "INV_Misc_Key_14", mountpet = "Ability_Mount_RidingHorse", weapon = "INV_Sword_04", armor = "INV_Chest_Chain",
  trinket = "INV_Misc_Rune_01", ring = "INV_Jewelry_Ring_03", neck = "INV_Jewelry_Necklace_07", cloak = "INV_Misc_Cape_10", recipe = "INV_Scroll_03", mount = "Ability_Mount_RidingHorse",
  pet = "INV_Box_PetCarrier_01", ["token"] = "INV_Misc_Token_ArgentDawn", boe = "INV_Misc_Coin_01", quest = "INV_Misc_Head_Dragon_01", material = "INV_Fabric_Silk_01" }
local KIND = { any = L["Everything else"], reserved = L["Soft reserved by somebody"], hard = L["Hard reserved before the raid"] }
local QUALITY = { max2 = 2, min3 = 3, min4 = 4, min5 = 5 }
local HOW = {
  roll = { L["Everybody rolls"], L["Highest roll wins"] }, plusone = { L["Everybody rolls"], L["Fewest items won goes first, then the roll"] },
  boosted = { L["Everybody rolls"], L["With a bonus for those who came often"] }, sr = { L["Only they roll"], "" }, hard = { L["It goes to that player"], L["Set before the raid"] },
  wm = { L["Most Warmarks wins and pays"], L["Off spec: a free roll"] }, council = { L["The loot council votes"], L["The loot master confirms"] },
  prio = { L["The priority list decides"], "" }, give = { L["It is given to"], "" }, group = { L["The game's own group loot"], L["Need before greed"] },
}
local STYLES = { "roll", "plusone", "boosted", "sr", "hard", "wm", "council", "prio", "give", "group" }

local function can() return (HSQ.Permissions:Can("loot.run") or HSQ.Permissions:Can("events.manage")) and true or false end
local function low(s) return s:sub(1, 1):upper() .. s:sub(2) end -- (only for words that start with a plain letter)

-- A rule in the words of this page: icon, quality, when, what, and a little more.
local function words(rule, last)
  local kind, quality, all = Charter.ReadMatch(rule.match)
  local o = type(rule.opts) == "table" and rule.opts or {}
  local x = { icon = "Interface\\Icons\\" .. (KIND_ICON[kind] or KIND_ICON.any), quality = QUALITY[quality] or 1 }
  local label = KIND[kind] or L[Charter.KIND_LABEL[kind] or Charter.TYPE_LABEL[kind] or ""]
  local q
  for _, d in ipairs(Charter.QUALITIES) do if d.value == quality and quality ~= "any" then q = L[d.label] end end
  if kind == "any" then label = q or (last and L["Everything else"] or L["Anything"]) elseif q then label = low(label) .. ", " .. q else label = low(label) end
  if all == false then label = label .. " *" end
  x.when = label
  local how = HOW[rule.style] or { L[Charter.STYLES[rule.style] or ""], "" }
  x.what, x.more = how[1], how[2]
  if rule.style == "sr" then x.more = (o.bonus or 0) > 0 and string.format(L["+%d for every raid in a row with the same reserve"], o.bonus) or L["Highest roll wins"]
  elseif rule.style == "give" then
    local to = o.to or "banker"
    x.what = to == "banker" and L["Guild bank"] or to == "disenchanter" and L["Disenchant"] or string.format(L["It goes to %s"], to)
    x.more = to == "banker" and (RL.run and RL.run.bank and string.format(L["Held by %s"], RL.run.bank) or L["The player named in the loot set-up"])
      or to == "disenchanter" and (RL.run and RL.run.de and string.format(L["By %s"], RL.run.de) or L["The player named in the loot set-up"]) or ""
  elseif rule.style == "prio" then x.more = string.format(L["Nobody on the list: %s"], L[Charter.STYLES[o.fallback or "roll"] or ""]) end
  return x
end
Win.RuleWords = words

local function sets()
  local o = {}
  for _, key in ipairs(Charter.BUNDLE_ORDER) do o[#o + 1] = { value = "bundle:" .. key, label = L[Charter.BUNDLES[key].name] } end
  for id, e in pairs(HSQ.Ledger:Latest("charter", "id")) do o[#o + 1] = { value = id, label = e.d.name or id } end
  return o
end

local function buildEditor(p)
  local e = F.Box(p, 600, 66, 322, 498, L["Change this line"])
  local w = { kind = "any", quality = "any", style = "roll", bonus = 10, to = "banker", fallback = "roll" }
  e.work = w
  local function label(text, y) local t = F.Text(e, 13, "dim"); t:SetPoint("TOPLEFT", 15, -y); t:SetText(text) return t end
  local function pick(text, y, options, key)
    local t = label(text, y)
    local b = F.Pick(e, 292, options, function(v) w[key] = v; e:Fit() end); b:SetPoint("TOPLEFT", 15, -y - 16)
    b.word = t
    return b
  end
  local function said(list) return function() local o = {} for _, x in ipairs(list()) do o[#o + 1] = { value = x.value, label = L[x.label] } end return o end end
  e.kind = pick(L["When the item is"], 44, said(function() return Charter.Kinds() end), "kind")
  e.quality = pick(L["And its quality is"], 94, said(function() return Charter.QUALITIES end), "quality")
  e.style = pick(L["Hand it out by"], 144, said(function() local o = {} for _, k in ipairs(STYLES) do o[#o + 1] = { value = k, label = Charter.STYLES[k] } end return o end), "style")
  e.bonusWord = label(L["Bonus roll for each raid the reserve was kept"], 194)
  e.bonus = F.Input(e, 90, "10"); e.bonus:SetPoint("TOPLEFT", 15, -210); e.bonus.edit:SetNumeric(true); e.bonus.edit:SetMaxLetters(4)
  e.to = pick(L["It goes to"], 194, said(function() return Charter.GIVE_TO end), "to")
  e.toName = F.Input(e, 292, L["Player's name"]); e.toName:SetPoint("TOPLEFT", 15, -242)
  e.fallback = pick(L["If nobody on the list wants it"], 194, said(function() local o = {} for _, k in ipairs(Charter.FALLBACKS) do o[#o + 1] = { value = k, label = Charter.STYLES[k] } end return o end), "fallback")
  local function rule()
    local to = w.to
    if w.style == "give" and to == "name" then
      to = Util.TypedName(e.toName.edit:GetText() or "")
      if not to or to == "" then return nil, L["Type the name of the player the item goes to."] end
    end
    return Charter.MakeRule(w.kind, w.quality, w.style, { bonus = tonumber(e.bonus.edit:GetText() or ""), to = to, fallback = w.fallback })
  end
  e.done = F.Pill(e, L["Done"], function()
    local r, why = rule()
    if not Win:Say(r, why) then return end
    if p.sel then p.draft.rules[p.sel] = r else
      -- a new line goes above the last one, which is for everything else
      if #p.draft.rules >= Charter.MAX_RULES then Win:Say(false, string.format(L["A set of rules holds up to %d rules."], Charter.MAX_RULES)); return end
      table.insert(p.draft.rules, math.max(1, #p.draft.rules), r)
    end
    p.edit, p.sel = nil, nil
    Win:Refresh()
  end, true); e.done:SetPoint("BOTTOMRIGHT", -14, 14)
  e.no = F.Pill(e, L["Cancel"], function() p.edit, p.sel = nil, nil; Win:Refresh() end); e.no:SetPoint("RIGHT", e.done, "LEFT", -8, 0)
  e.del = F.Pill(e, L["Remove"], function() if p.sel then table.remove(p.draft.rules, p.sel) end p.edit, p.sel = nil, nil; Win:Refresh() end); e.del:SetPoint("BOTTOMLEFT", 14, 14)
  function e:Load(r)
    local o = r and type(r.opts) == "table" and r.opts or {}
    w.kind, w.quality = "any", "any"
    if r then w.kind, w.quality = Charter.ReadMatch(r.match) end
    w.style = r and Charter.STYLES[r.style] and r.style or "roll"
    w.fallback = type(o.fallback) == "string" and o.fallback or "roll"
    local to = type(o.to) == "string" and o.to or "banker"
    w.to = (to == "banker" or to == "disenchanter") and to or "name"
    self.toName.edit:SetText(w.to == "name" and to or "")
    self.bonus.edit:SetText(tostring(type(o.bonus) == "number" and o.bonus or r and 0 or 10))
    self:SetHead(r and L["Change this line"] or L["Add a line"]); self.del:SetShown(r ~= nil)
    for _, k in ipairs({ "kind", "quality", "style", "to", "fallback" }) do self[k]:Set(w[k]) end
    self:Fit()
  end
  function e:Fit()
    local function show(b, on) b:SetShown(on); if b.word then b.word:SetShown(on) end end
    show(self.bonus, w.style == "sr"); self.bonusWord:SetShown(w.style == "sr")
    show(self.to, w.style == "give"); self.toName:SetShown(w.style == "give" and w.to == "name"); show(self.fallback, w.style == "prio")
  end
  return e
end

Win:Page("rules", {
  events = { "LEDGER_CHANGED", "RIGHTS_CHANGED", "ATLAS_NAMES", "RAID_LOOT_CHANGED" },
  build = function(p)
    p.hint = F.Shade(F.Text(p, 13.5, "soft")); p.hint:SetPoint("TOPLEFT", 22, -58)
    p.list = F.List(p, 55, function(r)
      r.back:SetAlpha(0); r.line:Hide(); r.lit:SetAlpha(0)
      local b = CreateFrame("Frame", nil, r); b:SetPoint("TOPLEFT"); b:SetPoint("BOTTOMRIGHT", 0, 5); b:EnableMouse(false)
      b:SetFrameLevel(r:GetFrameLevel() or 1)
      b.fill = F.Shape(b, "disc", 6, "BACKGROUND", 1); b.fill:Paint("pick"); b.ring = F.Shape(b, "mid", 6, "BORDER", 2)
      r.num = F.Text(b, 19, "gold", "LEFT", true); r.num:SetPoint("LEFT", 16, 0)
      r.rim = F.Fill(b, "line", "ARTWORK", 1); r.rim:SetSize(36, 36); r.rim:SetPoint("LEFT", 50, 0)
      r.pic = b:CreateTexture(nil, "ARTWORK", nil, 2); r.pic:SetSize(33, 33); r.pic:SetPoint("CENTER", r.rim); r.pic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      r.is = F.Text(b, 13, "dim"); r.is:SetPoint("TOPLEFT", 102, -7); r.is:SetText(L["When it is"])
      r.when = F.Text(b, 15, "text", "LEFT", true); r.when:SetPoint("BOTTOMLEFT", 102, 7)
      r.arrow = F.Sign(b, "right", 15, "gold")
      r.what = F.Text(b, 15, "text", "LEFT", true); r.more = F.Text(b, 13, "dim")
      r.change = F.Pill(b, L["Change"], function() p.edit, p.sel = true, r.at; p.editor:Load(p.draft.rules[r.at]); Win:Refresh() end); r.change:SetPoint("RIGHT", -12, 0)
      local function move(by) return function()
        local a, c = p.draft.rules, r.at + by
        if c >= 1 and c <= #a then a[r.at], a[c] = a[c], a[r.at]; if p.sel == r.at then p.sel = c end Win:Refresh() end
      end end
      r.down = K.IconButton(b, "down", 15, move(1), L["Down"]); r.down:SetPoint("RIGHT", r.change, "LEFT", -6, 0)
      r.up = K.IconButton(b, "up", 15, move(-1), L["Up"]); r.up:SetPoint("RIGHT", r.down, "LEFT", 0, 0)
      r.box = b
      K.Tip(r)
    end, function(r, rule, i)
      r.at = i
      local x = words(rule, i == #p.shown.rules)
      local half = p.edit and 190 or 280
      r.num:SetText(tostring(i)); r.pic:SetTexture(x.icon)
      local q = F.Shades(x.quality)
      r.rim:Tone(x.quality > 1 and q.full or "rim")
      r.when:SetText(x.when); r.when:SetWidth(half); r.what:SetText(x.what); r.more:SetText(x.more)
      r.arrow:ClearAllPoints(); r.arrow:SetPoint("LEFT", 108 + half, 0)
      r.what:ClearAllPoints(); r.what:SetPoint("TOPLEFT", 138 + half, -7); r.more:ClearAllPoints(); r.more:SetPoint("BOTTOMLEFT", 138 + half, 7)
      local right = p.draft and not p.edit and -170 or -12
      r.what:SetPoint("RIGHT", right, 0); r.more:SetPoint("RIGHT", right, 0)
      local on = p.draft ~= nil and not p.edit
      r.change:SetShown(on); r.up:SetShown(on and i > 1); r.down:SetShown(on and i < #p.shown.rules)
      local lit = p.edit and p.sel == i or p.hit == i
      if lit then r.box.fill:Paint("mine", "pick") else r.box.fill:Paint("pick") end
      r.box.ring:Paint(lit and "gold" or "line")
      K.Tip(r, nil, Charter.Describe(rule))
    end)
    p.editor = buildEditor(p)
    local foot = CreateFrame("Frame", nil, p); foot:SetPoint("BOTTOMLEFT", 18, 8); foot:SetSize(904, 40)
    p.foot = foot
    p.add = F.Pill(foot, "+  " .. L["Add a line"], function() p.edit, p.sel = true, nil; p.editor:Load(nil); Win:Refresh() end); p.add:SetPoint("LEFT")
    p.tryWord = F.Text(foot, 13.5, "dim"); p.tryWord:SetText(L["Try an item:"])
    p.try = F.Input(foot, 230, L["Item link or name"], function() p.tried = nil end, function(text)
      p.tried = Util.Trim(text or "") ~= "" and (RL:FindItem(text) or text) or nil
      Win:Refresh()
    end, true)
    HSQ.Widgets.TakeLinks(p.try.edit)
    p.result = F.Text(foot, 13.5, "text")
    p.try:SetPoint("LEFT", foot, "LEFT", 330, 0); p.tryWord:SetPoint("RIGHT", p.try, "LEFT", -10, 0)
    p.result:SetPoint("LEFT", p.try, "RIGHT", 12, 0); p.result:SetPoint("RIGHT")

    p.team = F.Pick(p, nil, function() local o = {} for _, t in ipairs(Teams:All()) do o[#o + 1] = { value = t.id, label = t.name } end return o end,
      function(v) p.teamId, p.chosen, p.draft, p.edit = v, nil, nil, nil; Win:Refresh() end)
    p.set = F.Pick(p, nil, sets, function(v) p.chosen, p.draft, p.edit = v, nil, nil; Win:Refresh() end)
    p.post = F.Pill(p, L["Post to the raid"], function()
      local channel = HSQ.Session:Channel()
      if not channel then Win:Say(false, L["Join a group to announce."]); return end
      Util.SendChat(L["Loot rules: "] .. p.shown.name, channel)
      for i, rule in ipairs(p.shown.rules) do if i > 6 then break end Util.SendChat(i .. ". " .. Charter.Describe(rule), channel) end
    end)
    p.use = F.Pill(p, L["Use these rules"], function()
      local t = Teams:Get(p.teamId)
      if not t then return end
      local copy = Util.DeepCopy(t)
      copy.charter = p.chosen
      if Win:Say(Teams:Save(copy)) then p.chosen = nil end
      Win:Refresh()
    end, true)
    p.custom = F.Pill(p, L["Change them"], function()
      p.draft = Util.DeepCopy(p.shown)
      local bundle = p.shownId:sub(1, 7) == "bundle:"
      p.draft.id = not bundle and p.shownId or nil
      p.draft.name = (p.draft.name or "") .. (bundle and " " .. L["(custom)"] or "")
      p.name.edit:SetText(p.draft.name)
      Win:Refresh()
    end)
    p.name = F.Input(p, 220, L["Name of these rules"], function(t) if p.draft then p.draft.name = t end end); p.name.edit:SetMaxLetters(40)
    p.save = F.Pill(p, L["Save and use"], function()
      p.draft.name = Charter.CleanName(p.draft.name)
      local ok, why = Charter:Save(p.draft)
      if not Win:Say(ok, why) then return end
      local t = Teams:Get(p.teamId)
      if t then local copy = Util.DeepCopy(t); copy.charter = ok.d.id; Win:Say(Teams:Save(copy)) end
      p.draft, p.chosen, p.edit = nil, nil, nil
      Win:Refresh()
    end, true)
    p.stop = F.Pill(p, L["Cancel"], function() p.draft, p.edit, p.sel = nil, nil, nil; Win:Refresh() end)
  end,
  refresh = function(p)
    local team = Teams:Get(p.teamId or RL.run and RL.run.team or Teams:Default()) or Teams:All()[1]
    p.teamId = team.id
    local guild, may = HSQ.DB:GuildKey() ~= nil, can()
    local used = team.charter or "bundle:sr_wm"
    p.shownId = p.chosen or used
    p.shown = p.draft or Charter:Get(p.shownId)
    if not p.draft then p.edit = nil end
    Win:Scene(Win:Painting(Win:Raid()))
    local editing = p.draft ~= nil
    p.team:SetShown(not editing and #Teams:All() > 1); p.team:Set(team.id, team.name)
    p.set:SetShown(not editing); p.set:Set(p.shownId, L[p.shown.name or ""])
    p.post:SetShown(not editing and HSQ.Session:Channel() ~= nil)
    p.use:SetShown(not editing and guild and may and p.shownId ~= used); p.custom:SetShown(not editing and guild and may)
    p.name:SetShown(editing); p.save:SetShown(editing); p.stop:SetShown(editing)
    Win:Head(L["Rules"], editing and L["Your own version"] or not guild and L["Ready-made rules"] or team.name .. (p.shownId == used and ", " .. L["in use"] or ""), { p.save, p.stop, p.name, p.use, p.custom, p.post, p.set, p.team })
    -- tonight's loot may go by another way than the guild's rules: said here
    local run = RL:Active() and RL.run or nil
    p.hint:SetText(run and not (RL.BY_KEY[run.sys] or {}).guild and string.format(L["This raid goes by: %s. The guild's own rules are below."], RL:SystemLabel(run.sys)) or L["For every item, the first line that fits decides."])
    p.list:ClearAllPoints(); p.list:SetPoint("TOPLEFT", 18, -82); p.list:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", p.edit and -350 or -18, 48)
    p.hit = nil
    p.result:SetText("")
    if p.tried then
      local desc = Items.Describe(p.tried)
      local rule, at
      if desc then rule, at = Charter.Evaluate(p.shown, desc, {}) end
      if rule then p.hit = at; p.result:SetText(string.format(L["Line %d: %s"], at, words(rule, at == #p.shown.rules).what)) else p.result:SetText(L["This item is not known yet."]) end
      if at then p.list.offset = math.max(0, math.min(p.list.offset, at - 1)); if at > p.list.offset + 8 then p.list.offset = at - 8 end end
    end
    p.list:SetData(p.shown.rules)
    p.editor:SetShown(p.edit and true or false); p.foot:SetShown(not p.edit); p.add:SetShown(editing)
  end,
})
