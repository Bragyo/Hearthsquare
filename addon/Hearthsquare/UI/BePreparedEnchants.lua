-- Be Prepared sub-tab "Enchants" (the shell is UI/BePrepared.lua). Two views:
--   "My enchants"  everyone: my own gear slot by slot, the guild's verdict on
--                  each enchant (Best, Acceptable, Weak, Missing, Not rated) and
--                  what would be better,
--   the ratings    those who may edit the Be Prepared guild list: every enchant
--                  the guild has seen, sorted into tiers per slot and role
--                  group, and which slots are required.
-- Everything shown and written comes from Guild/Enchants.lua: this file only asks it.
local _, HSQ = ...
local Page = HSQ:NewModule("BePreparedEnchants")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local GAP, TILE_H, PICK_H = 10, 52, 40
local DOT = "  \194\183  "
local ENCHANT_ICON = "Interface\\Icons\\Trade_Engraving"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
-- the theme role each verdict is painted with ("muted": the page's grey ink; none: the normal ink)
local STATUS_ROLE = { best = "good", weak = "bad", missing = "bad", none = "muted" }

local frames = {} -- the built tab (one), for the refresh on what the guild learns

---------------------------------------------------------------------------
-- Small helpers (the same shapes as the other sub-tabs)
---------------------------------------------------------------------------
local function size(f)
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

local function place(frame, parent, x, y, w, h)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:SetSize(math.max(10, w), math.max(10, h))
end

local function fill(list, parent, bottom, top)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(top or 0))
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

local function fitEmpty(list, width)
  if not list.empty or type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

-- A verdict in the page's colors.
local function statusText(status)
  local E = HSQ.Enchants
  local words = E.TierName(status)
  local role = STATUS_ROLE[status]
  local hex
  if role == "muted" then
    hex = HSQ.Theme and HSQ.Theme.PageHex and HSQ.Theme:PageHex("muted") or nil
  elseif role and HSQ.Skin then
    local r, g, b = HSQ.Skin:Role(role)
    if type(r) == "number" and type(g) == "number" and type(b) == "number" then
      hex = string.format("|cff%02x%02x%02x", math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
    end
  end
  local shown = type(hex) == "string" and (hex .. words .. "|r") or words
  return HSQ.Skin and HSQ.Skin.InkText and HSQ.Skin:InkText(shown) or shown
end
Page.StatusText = statusText

local function show(part, on)
  if part and part.SetShown then part:SetShown(on and true or false) end
end

---------------------------------------------------------------------------
-- The sub-tab
---------------------------------------------------------------------------
local function enchantsTab(f)
  local E = HSQ.Enchants
  local view = "mine"          -- "mine" | "guild"
  local pickedSlot             -- my gear: the picked slot
  local selKind, selGroup = 5, E.ALL
  local pickedId               -- the ratings: the picked enchant

  -- my own gear
  local tiles = {
    W.StatTile(f, "check", L["Enchanted"]),
    W.StatTile(f, "warning", L["Weak"]),
    W.StatTile(f, "search", L["Missing"]),
  }
  HSQ.Help:Anchor("prep.ench.tiles", tiles[1], tiles[#tiles])
  local gearCard = W.Card(f, L["My enchants"])
  HSQ.Help:Anchor("prep.ench.list", gearCard)
  local gearList = W.RichList(gearCard.body, 36)
  gearList.rightWidth = 92
  gearList.emptyText = L["Nothing you wear takes an enchant."]
  fill(gearList, gearCard.body, 12)
  local betterCard = W.Card(f, L["What would be better"])
  HSQ.Help:Anchor("prep.ench.better", betterCard)
  local bb = betterCard.body
  local better = wrapped(bb)
  better:SetPoint("TOPLEFT", 0, 0)
  better:SetPoint("RIGHT", bb, "RIGHT", 0, 0)
  local toGuild = W.Button(bb, L["Rate enchants"], 150, function()
    view = "guild"
    f:Refresh()
  end, "stone")
  toGuild:SetPoint("BOTTOMLEFT", bb, "BOTTOMLEFT", 0, 0)
  W.AttachHelp(toGuild, L["Rate enchants"], L["Sort the enchants the guild has seen into Best, Acceptable and Weak, and mark slots as required."])
  HSQ.Help:Anchor("prep.ench.rate", toGuild)

  -- the guild's ratings
  local kindOptions = {}
  for _, kind in ipairs(E.KINDS) do
    local words = E.KindName(kind)
    kindOptions[#kindOptions + 1] = { value = kind, label = words }
  end
  local kindDrop = W.Dropdown(f, 160, kindOptions, function(v)
    selKind, pickedId = v, nil
    f:Refresh()
  end)
  W.Label(f, L["Slot"], kindDrop)
  local groupOptions = {}
  for _, group in ipairs(E.GROUPS) do
    local words = E.GroupName(group)
    groupOptions[#groupOptions + 1] = { value = group, label = words }
  end
  local groupDrop = W.Dropdown(f, 130, groupOptions, function(v)
    selGroup = v
    f:Refresh()
  end)
  W.Label(f, L["Rated for"], groupDrop)
  local toMine = W.Button(f, L["My enchants"], 130, function()
    view = "mine"
    f:Refresh()
  end, "stone")
  local knownCard = W.Card(f, L["Known enchants"])
  local knownList = W.RichList(knownCard.body, 36)
  knownList.rightWidth = 92
  knownList.emptyText = L["No enchant is known for this slot yet. They appear as guildmates share their gear."]
  fill(knownList, knownCard.body, 12)
  local rateCard = W.Card(f, L["Rate the picked enchant"])
  local rb = rateCard.body
  local about = wrapped(rb)
  about:SetPoint("TOPLEFT", 0, 0)
  about:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
  if about.SetMaxLines then about:SetMaxLines(3) end
  local note = wrapped(rb, "GameFontDisableSmall")
  local function say(text)
    note:SetText(text or "")
    f.enchants.words.note = text or ""
  end

  local function rate(tier)
    if not pickedId then say(L["Pick an enchant first."]) return end
    local ok, why = E:SetTier(pickedId, selKind, selGroup, tier)
    if not ok then say(why) return end
    say(tier and L["Saved in the guild's ratings."] or L["Rating taken off."])
    f:Refresh()
  end
  local bestBtn = W.Button(rb, L["Best"], 104, function() rate("best") end, "crimson")
  bestBtn:SetPoint("TOPLEFT", rb, "TOPLEFT", 0, -46)
  local okBtn = W.Button(rb, L["Acceptable"], 104, function() rate("ok") end, "stone")
  okBtn:SetPoint("LEFT", bestBtn, "RIGHT", 8, 0)
  local weakBtn = W.Button(rb, L["Weak"], 104, function() rate("weak") end, "stone")
  weakBtn:SetPoint("TOPLEFT", bestBtn, "BOTTOMLEFT", 0, -6)
  local noneBtn = W.Button(rb, L["Not rated"], 104, function() rate(nil) end, "quiet")
  noneBtn:SetPoint("LEFT", weakBtn, "RIGHT", 8, 0)
  W.AttachHelp(noneBtn, L["Not rated"], L["Takes the rating off. The enchant then counts as enchanted, nothing more."])
  local reqLine = wrapped(rb)
  reqLine:SetPoint("TOPLEFT", weakBtn, "BOTTOMLEFT", 0, -10)
  reqLine:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
  if reqLine.SetMaxLines then reqLine:SetMaxLines(2) end
  local reqBtn = W.Button(rb, L["Require this slot"], 212, function()
    local on = not E:Required(selKind, selGroup)
    local ok, why = E:SetRequired(selKind, selGroup, on)
    if not ok then say(why) return end
    say(on and L["This slot is required now."] or L["This slot is no longer required."])
    f:Refresh()
  end, "stone")
  reqBtn:SetPoint("TOPLEFT", weakBtn, "BOTTOMLEFT", 0, -42)
  W.AttachHelp(reqBtn, L["Require this slot"], L["On a required slot a weak or missing enchant counts against a raider on the Readiness tab."])
  local askBtn = W.Button(rb, L["Ask the guild"], 212, function()
    local ok, why = E:AskGuild()
    say(ok and L["Asked. Answers arrive over the next minute."] or why)
  end, "quiet")
  askBtn:SetPoint("TOPLEFT", reqBtn, "BOTTOMLEFT", 0, -6)
  W.AttachHelp(askBtn, L["Ask the guild"], L["Asks the addons of guildmates who are online which enchants they wear. Members who keep their gear private do not answer."])
  note:SetPoint("TOPLEFT", askBtn, "BOTTOMLEFT", 0, -8)
  note:SetPoint("RIGHT", rb, "RIGHT", 0, 0)

  local mineParts = { tiles[1], tiles[2], tiles[3], gearCard, betterCard }
  local guildParts = { kindDrop, groupDrop, toMine, knownCard, rateCard }
  f.enchants = { tiles = tiles, gearList = gearList, better = better, toGuild = toGuild, kindDrop = kindDrop,
    groupDrop = groupDrop, toMine = toMine, knownList = knownList, about = about, note = note, reqLine = reqLine,
    reqBtn = reqBtn, askBtn = askBtn, bestBtn = bestBtn, okBtn = okBtn, weakBtn = weakBtn, noneBtn = noneBtn,
    words = {} } -- words: what each wrapped text says now

  local function layout()
    local w, h = size(f)
    if not w then return end
    local leftW = math.floor((w - GAP) * 0.56)
    local rightW = w - leftW - GAP
    -- my own gear
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    place(gearCard, f, 0, top, leftW, h - top)
    place(betterCard, f, leftW + GAP, top, rightW, h - top)
    fitEmpty(gearList, leftW - 24)
    -- the ratings
    kindDrop:ClearAllPoints()
    kindDrop:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -16)
    groupDrop:ClearAllPoints()
    groupDrop:SetPoint("LEFT", kindDrop, "RIGHT", GAP, 0)
    toMine:ClearAllPoints()
    toMine:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -16)
    top = PICK_H + GAP
    place(knownCard, f, 0, top, leftW, h - top)
    place(rateCard, f, leftW + GAP, top, rightW, h - top)
    fitEmpty(knownList, leftW - 24)
    local inner = math.max(120, rightW - 24)
    local half = math.floor((inner - 8) / 2)
    bestBtn:SetWidth(half); okBtn:SetWidth(half); weakBtn:SetWidth(half); noneBtn:SetWidth(half)
    reqBtn:SetWidth(inner); askBtn:SetWidth(inner)
  end
  f:SetScript("OnSizeChanged", layout)

  local function pickMine(row)
    pickedSlot = row.slot
    f:Refresh()
  end
  local function pickKnown(row)
    pickedId = row.id
    say("")
    f:Refresh()
  end

  local function refreshMine()
    local rows, role = E:MyRows()
    local data = {}
    local done, total, weak, missing = 0, 0, 0, 0
    local picked
    for _, r in ipairs(rows) do
      total = total + 1
      if r.status == "missing" then missing = missing + 1 else done = done + 1 end
      if r.status == "weak" then weak = weak + 1 end
      if r.slot == pickedSlot then picked = r end
      local d = HSQ.Items and HSQ.Items.Describe and HSQ.Items.Describe(r.link) or nil
      local parts = { r.words or L["No enchant"] }
      if r.required then parts[#parts + 1] = L["Required"] end
      local words = table.concat(parts, DOT)
      local row = { slot = r.slot, icon = d and d.icon or QUESTION, link = r.link, selected = pickedSlot == r.slot,
        onClick = pickMine, tipExtra = r.advice, right = statusText(r.status) }
      row.title = E.KindName(r.kind)
      row.line = words
      data[#data + 1] = row
    end
    if not picked then pickedSlot = nil end
    gearList:SetData(data)
    fitEmpty(gearList, gearList:GetWidth())
    tiles[1]:Set(total > 0 and string.format(L["%d of %d"], done, total) or "-")
    tiles[2]:Set(weak)
    tiles[3]:Set(missing)

    local lines = {}
    if picked then
      local d = HSQ.Items and HSQ.Items.Describe and HSQ.Items.Describe(picked.link) or nil
      local item = d and type(d.link) == "string" and not Util.IsSecret(d.link) and d.link or picked.link
      lines[#lines + 1] = E.KindName(picked.kind) .. ": " .. tostring(item)
      lines[#lines + 1] = string.format(L["Enchant: %s"], picked.words or L["None"])
      if picked.status == "missing" then
        lines[#lines + 1] = picked.required and L["The guild requires an enchant here"] or L["No enchant on this item"]
      elseif picked.status == "none" then
        lines[#lines + 1] = L["The guild has not rated this enchant."]
      else
        lines[#lines + 1] = string.format(L["The guild rates it: %s"], E.TierName(picked.status))
        if picked.required then lines[#lines + 1] = L["This slot is required."] end
      end
      local rated = E:Rated(picked.kind, role)
      if #rated.best > 0 then lines[#lines + 1] = string.format(L["Best: %s"], E:Names(rated.best, 6)) end
      if #rated.ok > 0 then lines[#lines + 1] = string.format(L["Acceptable: %s"], E:Names(rated.ok, 6)) end
      if #rated.best == 0 and #rated.ok == 0 then lines[#lines + 1] = L["The guild has not rated enchants for this slot."] end
    else
      if E:HasRatings() then
        lines[#lines + 1] = L["Pick a slot to see what the guild rates for it."]
      else
        lines[#lines + 1] = L["The guild has not rated enchants yet. Until it does, a slot counts as enchanted or not."]
      end
      lines[#lines + 1] = string.format(L["Rated for your role: %s"], E.GroupName(role))
      -- a member who may not rate reads who can (the button for it is hidden from them)
      if not E:CanEdit() then
        lines[#lines + 1] = L["Enchants are rated by ranks with the right \"Manage raid supplies\" and by Consumable Managers."]
      end
    end
    local shown = table.concat(lines, "\n")
    better:SetText(shown)
    f.enchants.words.better = shown
  end

  local function refreshGuild()
    kindDrop:SetValue(selKind)
    groupDrop:SetValue(selGroup)
    local data = {}
    local picked
    for _, k in ipairs(E:Known(selKind)) do
      local own = E:OwnTier(k.id, selKind, selGroup)
      local tier, from = E:TierOf(k.id, selKind, selGroup)
      local words
      if own then
        words = string.format(L["Rated for %s"], E.GroupName(selGroup))
      elseif tier then
        if selKind == E.TWO_HAND and not E:OwnTier(k.id, selKind, from) then
          words = L["From the rating for the main hand"]
        else
          words = string.format(L["From the rating for %s"], E.GroupName(from))
        end
      else
        words = k.seen and L["Seen on guild gear"] or L["Not seen on this computer"]
      end
      local row = { id = k.id, icon = ENCHANT_ICON, selected = pickedId == k.id, onClick = pickKnown,
        right = statusText(tier or "none"), tier = tier }
      row.title = k.words
      row.line = words
      row.tooltip = { title = k.words, body = string.format(L["Enchant %d"], k.id) }
      if k.id == pickedId then picked = row end
      data[#data + 1] = row
    end
    if pickedId and not picked then pickedId = nil end
    knownList:SetData(data)
    fitEmpty(knownList, knownList:GetWidth())
    knownCard:SetTitle(E.KindName(selKind) .. DOT .. E.GroupName(selGroup))
    local aboutWords = L["Pick an enchant, then say how good it is on this slot."]
    if picked then aboutWords = picked.title .. DOT .. E.TierName(picked.tier or "none") end
    about:SetText(aboutWords)
    local required = E:Required(selKind, selGroup)
    local reqWords
    if required then
      reqWords = string.format(L["%s is required for %s."], E.KindName(selKind), E.GroupName(selGroup))
    else
      reqWords = string.format(L["%s is not required for %s."], E.KindName(selKind), E.GroupName(selGroup))
    end
    reqLine:SetText(reqWords)
    f.enchants.words.about, f.enchants.words.required = aboutWords, reqWords
    reqBtn:SetText(required and L["Stop requiring this slot"] or L["Require this slot"])
    local wait = E:AskWait()
    if wait > 0 then
      askBtn:SetEnabledWhy(false, Util.Plural(math.ceil(wait / 60), L["Wait 1 minute before asking again."], L["Wait %d minutes before asking again."]))
    else
      askBtn:SetEnabledWhy(true)
    end
  end

  function f:Refresh()
    layout()
    local canEdit = E:CanEdit()
    if not canEdit then view = "mine" end
    local guild = view == "guild"
    for _, part in ipairs(mineParts) do show(part, not guild) end
    for _, part in ipairs(guildParts) do show(part, guild) end
    show(kindDrop.label, guild)
    show(groupDrop.label, guild)
    show(toGuild, canEdit and not guild)
    f.enchants.view = view
    if guild then refreshGuild() else refreshMine() end
  end

  frames[#frames + 1] = f
end

---------------------------------------------------------------------------
-- The sub-tab joins the shell; it follows what the guild learns and rates
---------------------------------------------------------------------------
local Shell = HSQ.BePrepared
if Shell and Shell.RegisterTab then
  Shell:RegisterTab({ key = "enchants", label = "Enchants", order = 35, build = enchantsTab,
    visible = function() return HSQ.Enchants ~= nil end })
end

function Page:OnEnable()
  local refresh = Util.Throttle(function()
    for _, f in ipairs(frames) do
      if f.IsVisible and f:IsVisible() and type(f.Refresh) == "function" then HSQ.SafeCall(f.Refresh, f) end
    end
  end, 0.5)
  HSQ:On("ENCHANTS_CHANGED", refresh)
  HSQ:On("GEAR_UPDATED", function(name) if name == HSQ.Members.me then refresh() end end)
end
