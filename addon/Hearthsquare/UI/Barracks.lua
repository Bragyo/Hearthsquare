-- Barracks: the Bounty Board (players to watch out for), the requests board
-- (UI/ContractsTab.lua) and the guild's PvP ranking.
-- Every tab is built from the shared page parts: stat tiles on top, cards with
-- rich rows below, and a layout() that runs again whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Util, Theme = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Theme
local Bounty, Heroes = HSQ.Bounty, HSQ.Heroes

local GAP, TILE_H = 10, 52
local FORM_H = 166 -- the "Add a player" card
local PLAN_H = 140 -- the "Fight as a guild" card
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local QUESTION = ICONS .. "INV_Misc_QuestionMark"

---------------------------------------------------------------------------
-- Small helpers shared by the tabs
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

-- Width and height of a tab, or nil while it has no size yet.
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

-- A list inside a card: leaves room below for the "N more (scroll)" note.
local function fill(list, parent, bottom)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

-- Long "nothing here" notes wrap inside their list instead of running past the card.
local function fitEmpty(list, width)
  if not list.empty then return end
  if type(width) ~= "number" then width = list:GetWidth() end
  if type(width) ~= "number" then return end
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

-- Tab moves through a form's boxes in order.
local function tabOrder(...)
  local boxes = { ... }
  for i, box in ipairs(boxes) do
    local nextBox = boxes[i % #boxes + 1]
    box:SetScript("OnTabPressed", function() nextBox:SetFocus() end)
  end
end

-- "Label: value" with the label in the page's heading color.
local function fact(label, value)
  return Theme:PageHex("heading") .. label .. ":|r " .. tostring(value)
end

-- A row about a guild member: class icon and class-colored name. Clicking opens their page.
local function person(row, name)
  local m = name and HSQ.Members:Get(name)
  if m then row.member = name end -- pointing at the row shows their hover card
  local class = m and m.class
  local MC = HSQ.MemberCard
  if class then
    row.setIcon = function(tex) MC.ClassIcon(tex, class) end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then row.color = { c.r, c.g, c.b } end
  else
    row.icon = icon("people", "INV_Misc_GroupNeedMore")
  end
  if m and not row.onClick then row.onClick = function() MC:Show(name) end end
  return row
end

-- The picked thing at the top of a details card: its picture, a name that may
-- wrap over three lines, and wrapped lines of facts below it. (The kit has no
-- such part; the requests board and Artisan's Row use the same one.)
local function detail(body)
  local d = { bottom = 0 }
  d.icon = body:CreateTexture(nil, "ARTWORK")
  d.icon:SetSize(32, 32)
  d.icon:SetPoint("TOPLEFT", 0, 0)
  d.name = W.Text(body, "", "GameFontNormal")
  d.name:SetPoint("TOPLEFT", d.icon, "TOPRIGHT", 8, 0)
  d.name:SetWidth(160)
  d.name:SetWordWrap(true)
  d.name:SetJustifyV("TOP")
  if d.name.SetMaxLines then d.name:SetMaxLines(3) end
  d.info = wrapped(body)
  -- the facts start under the picture, or under the name when it is taller
  function d:Place()
    local h = self.name:GetStringHeight()
    if type(h) ~= "number" then h = 16 end
    self.info:ClearAllPoints()
    self.info:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(math.max(32, h) + 8))
    self.info:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, self.bottom)
  end
  function d:Width(w)
    self.name:SetWidth(math.max(40, w - 40))
    self:Place()
  end
  function d:Set(tex, name, lines, bottom)
    self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    self.icon:SetTexture(tex or QUESTION)
    self.name:SetText(name or "")
    if HSQ.Skin then self.name:SetTextColor(HSQ.Skin:Color(body, "accent")) else self.name:SetTextColor(Theme:Color("accent")) end
    self.info:SetText(type(lines) == "table" and table.concat(lines, "\n") or (lines or ""))
    self.bottom = bottom or 0
    self:Place()
  end
  d:Place()
  return d
end

---------------------------------------------------------------------------
-- Bounty Board: the watch list, the picked player, and the form to add one
---------------------------------------------------------------------------
local function kindIcon(cat)
  local paint = W.Thing(cat == "ninja" and "ninja-looter" or cat == "scam" and "scammer" or cat == "toxic" and "toxic" or "other")
  if paint then return paint end
  if cat == "ninja" then return icon("chest", "INV_Box_01") end
  if cat == "scam" then return icon("coins", "INV_Misc_Coin_01") end
  if cat == "toxic" then return icon("skull", "INV_Misc_Bone_HumanSkull_01") end
  return icon("eye", "INV_Misc_Spyglass_02")
end

local function kindName(cat) return L[Bounty.CATEGORY_LABEL[cat] or cat or "?"] end

local function bountyTab(f)
  local officer = false
  local selectedKey, selected -- the picked player (the newest until another is clicked)
  local cat, guild = "ninja", false

  -- how many are listed, and for what
  local tiles = { W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Players listed"]) }
  for _, c in ipairs(Bounty.CATEGORIES) do tiles[#tiles + 1] = W.StatTile(f, kindIcon(c), kindName(c)) end

  HSQ.Help:Anchor("barracks.bounty.tiles", tiles[1], tiles[#tiles])

  -- the list, with a search box in the card's heading
  local card = W.Card(f, L["Bounty Board"])
  HSQ.Help:Anchor("barracks.bounty.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 84
  fill(list, card.body)
  local search = W.SearchBox(card, 150, L["Find a player"], function() f:Refresh() end)
  search:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -7)
  card.title:SetPoint("RIGHT", search, "LEFT", -8, 0)
  HSQ.Help:Anchor("barracks.bounty.search", search)
  card.title:SetWordWrap(false)

  -- the picked player
  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("barracks.bounty.details", details)
  local db = details.body
  local pick = detail(db)
  local remove = W.Button(db, L["Remove"], 100, function()
    local b = selected
    if not b then return end
    W.Confirm("HSQ_BOUNTYDEL", string.format(L["Remove %s from the Bounty Board?"], b.name), function()
      Bounty:Remove(b.name, b.guild)
      f:Refresh()
    end)
  end, "stone")
  remove:SetPoint("BOTTOMLEFT", 0, 0)

  -- add a player (or paste a whole list)
  local form = W.Card(f, L["Add a player"])
  HSQ.Help:Anchor("barracks.bounty.form", form)
  local fb = form.body
  local catOpts = {}
  for _, c in ipairs(Bounty.CATEGORIES) do catOpts[#catOpts + 1] = { value = c, label = Bounty.CATEGORY_LABEL[c] } end
  local catBtn = W.Cycle(fb, 120, catOpts, function(v) cat = v end)
  catBtn:SetPoint("TOPRIGHT", fb, "TOPRIGHT", 0, -16)
  W.Label(fb, L["Kind"], catBtn)
  local nameBox = W.EditBox(fb, 120)
  nameBox:SetPoint("TOPLEFT", 0, -17)
  nameBox:SetPoint("RIGHT", catBtn, "LEFT", -8, 0)
  if nameBox.SetMaxBytes then nameBox:SetMaxBytes(Util.NAME_MAX) end -- a full name: first name and surname
  W.Label(fb, L["Name"], nameBox)
  W.AttachHelp(nameBox, L["Name"], L["The player to watch out for."])
  local whereBtn = W.Cycle(fb, 120, { { value = false, label = "My list" }, { value = true, label = "Guild list" } }, function(v) guild = v end)
  whereBtn:SetPoint("TOPRIGHT", catBtn, "BOTTOMRIGHT", 0, -24)
  W.Label(fb, L["Which list"], whereBtn)
  W.AttachHelp(whereBtn, L["Which list"], L["My list is private to you. The guild list is shared with everyone and kept by officers."])
  local reasonBox = W.EditBox(fb, 200)
  reasonBox:SetPoint("TOPLEFT", nameBox, "BOTTOMLEFT", 0, -26)
  if reasonBox.SetMaxBytes then reasonBox:SetMaxBytes(200) end
  W.Label(fb, L["Reason (optional)"], reasonBox)
  W.AttachHelp(reasonBox, L["Details"], L["What happened, so others know (optional)."])
  tabOrder(nameBox, reasonBox)
  local addBtn = W.Button(fb, L["Add"], 90, function()
    local n = Util.TypedName(nameBox:GetText() or "") or "" -- ("Neo Andersons" or "Neo-Andersons": one way to write it)
    if n == "" then HSQ:Print(L["Enter a name first."]) return end
    local reason = Util.Trim(reasonBox:GetText() or "")
    local ok, why = Bounty:Add(n, cat, reason ~= "" and reason or nil, nil, guild)
    if ok then
      nameBox:SetText("")
      reasonBox:SetText("")
      selectedKey = n:lower()
      f:Refresh()
    else
      HSQ:Print(L["Couldn't add: "] .. tostring(why))
    end
  end, "crimson")
  addBtn:SetPoint("BOTTOMLEFT", 0, 0)
  local importBtn = W.Button(fb, L["Import list"], 110, function()
    HSQ.MemberCard.AskText("HSQ_BOUNTY_IMPORT", L["Paste names, one per line (\"Name - reason\"):"], "", function(text)
      HSQ:Print(string.format(L["Names imported: %d."], Bounty:Import(text, guild)))
      f:Refresh()
    end)
  end, "stone")
  importBtn:SetPoint("LEFT", addBtn, "RIGHT", 6, 0)
  W.AttachHelp(importBtn, L["Import list"], L["Paste a list you already keep: one player per line, with the reason after a dash."])

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- small windows give the tiles' room to the cards; narrow ones drop the last tile
    local tilesOn = h >= 430
    local shown = {}
    for i, t in ipairs(tiles) do
      local on = tilesOn and (i < #tiles or w >= 740)
      t:SetShown(on)
      if on then shown[#shown + 1] = t end
    end
    local top = 0
    if tilesOn then
      W.LayoutTiles(f, shown, GAP, 0)
      top = TILE_H + GAP
    end
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.54)
    local x, rightW = leftW + GAP, w - leftW - GAP
    local formH = math.min(FORM_H, rest)
    place(card, f, 0, top, leftW, rest)
    place(details, f, x, top, rightW, rest - formH - GAP)
    place(form, f, x, top + rest - formH, rightW, formH)
    search:SetWidth(math.max(110, math.min(220, math.floor(leftW * 0.42))))
    pick:Width(rightW - 24)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    officer = HSQ.Permissions:Can("members.manage") and true or false
    if not officer then guild = false end
    layout()
    whereBtn:SetShown(officer)
    whereBtn.label:SetShown(officer)
    whereBtn:SetValue(guild)
    -- without the list choice the reason box takes the whole row
    reasonBox:SetPoint("RIGHT", officer and whereBtn or fb, officer and "LEFT" or "RIGHT", officer and -8 or 0, 0)

    local all = Bounty:All()
    local counts = {}
    for _, b in ipairs(all) do counts[b.cat] = (counts[b.cat] or 0) + 1 end
    tiles[1]:Set(#all)
    for i, c in ipairs(Bounty.CATEGORIES) do tiles[i + 1]:Set(counts[c] or 0) end

    local query = Util.Trim(search:GetText() or ""):lower()
    local rows, picked = {}, nil
    for _, b in ipairs(all) do
      local reason = b.reason or ""
      if query == "" or b.name:lower():find(query, 1, true) or reason:lower():find(query, 1, true) then
        local key = b.name:lower()
        local row = {
          entry = b, icon = kindIcon(b.cat), title = b.name,
          line = kindName(b.cat) .. (reason ~= "" and (DOT .. reason) or ""),
          right = (b.guild and (b.by or L["Guild"]) or L["Mine"]) .. "\n" .. (b.t and date("%d %b", b.t) or ""),
          tooltip = { title = b.name, body = reason .. (b.by and ("\n" .. L["Added by "] .. b.by) or "") },
          onClick = function() selectedKey = key; f:Refresh() end,
        }
        if key == selectedKey then picked = row end
        rows[#rows + 1] = row
      end
    end
    picked = picked or rows[1]
    selected = picked and picked.entry or nil
    selectedKey = selected and selected.name:lower() or nil
    if picked then picked.selected = true end
    list.emptyText = #all > 0 and L["Nobody matches."] or L["Nobody on the Bounty Board."]
    list:SetData(rows)
    fitEmpty(list)

    -- the picked player
    local b = selected
    local mayRemove = b ~= nil and (officer or not b.guild)
    remove:SetShown(mayRemove)
    if not b then
      pick:Set(icon("skull", "INV_Misc_Bone_HumanSkull_01"), L["How the Bounty Board works"],
        L["List players to watch out for: ninja looters, scammers and the like. Hearthsquare warns you when one joins your group, whispers you, trades with you, or when you hover over them. Your own list is private; the guild list is kept by officers and shared with everyone."])
      return
    end
    local lines = { fact(L["Kind"], kindName(b.cat)) }
    if b.reason and b.reason ~= "" then lines[#lines + 1] = fact(L["Reason"], b.reason) end
    lines[#lines + 1] = fact(L["List"], b.guild and L["Guild list"] or L["My list"])
    lines[#lines + 1] = fact(L["Added"], (b.by or "?") .. (b.t and (DOT .. W.When(b.t)) or ""))
    lines[#lines + 1] = HSQ.Settings:Get("bountyWarn")
      and L["You are warned when this player joins your group, whispers you, trades with you, or when you hover over them."]
      or L["Bounty Board warnings are switched off in Settings."]
    pick:Set(kindIcon(b.cat), b.name, lines, mayRemove and 32 or 0)
  end
  HSQ:On("BOUNTY_CHANGED", function() if f:IsVisible() then f:Refresh() end end)
end

---------------------------------------------------------------------------
-- PvP: the guild's honorable kills, ranked
---------------------------------------------------------------------------
local function pvpTab(f)
  local tiles = {
    W.StatTile(f, icon("swords", "Ability_Warrior_BattleShout"), L["Guild kills"]),
    W.StatTile(f, icon("trophy", "INV_Misc_Token_ArgentCrusade"), L["Your rank"]),
    W.StatTile(f, icon("star", "INV_Misc_Note_01"), L["Your kills"]),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members ranked"]),
  }

  HSQ.Help:Anchor("barracks.pvp.tiles", tiles[1], tiles[4])

  local card = W.Card(f, L["Honorable kills"])
  HSQ.Help:Anchor("barracks.pvp.list", card)
  local list = W.RichList(card.body, 36)
  list.rightWidth = 70
  list.emptyText = L["PvP records appear as guildmates share their statistics."]
  fill(list, card.body)

  -- plan a night of battlegrounds (the events live in the War Room)
  local plan = W.Card(f, L["Fight as a guild"])
  HSQ.Help:Anchor("barracks.pvp.plan", plan)
  local planText = wrapped(plan.body)
  planText:SetPoint("TOPLEFT", 0, 0)
  planText:SetPoint("BOTTOMRIGHT", plan.body, "BOTTOMRIGHT", 0, 32)
  planText:SetText(L["Create an event in the War Room (e.g. \"Warsong Gulch premade\") and guildmates sign up by role."])
  local signup = W.Button(plan.body, L["Battleground night"], 170, function() MainWindow:Open("warroom") end, "crimson")
  signup:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("barracks.pvp.night", signup)

  -- where the numbers come from, and whether yours are in
  local about = W.Card(f, L["About these numbers"])
  HSQ.Help:Anchor("barracks.pvp.about", about)
  local aboutText = wrapped(about.body)
  aboutText:SetPoint("TOPLEFT", 0, 0)
  aboutText:SetPoint("BOTTOMRIGHT", about.body, "BOTTOMRIGHT", 0, 0)

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- small windows give the tiles' room to the cards
    local tilesOn = h >= 430
    for _, t in ipairs(tiles) do t:SetShown(tilesOn) end
    local top = 0
    if tilesOn then
      W.LayoutTiles(f, tiles, GAP, 0)
      top = TILE_H + GAP
    end
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.56)
    local x, rightW = leftW + GAP, w - leftW - GAP
    local planH = math.min(PLAN_H, rest)
    place(card, f, 0, top, leftW, rest)
    place(plan, f, x, top, rightW, planH)
    place(about, f, x, top + planH + GAP, rightW, rest - planH - GAP)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local me = HSQ.Members.me
    local Privacy = HSQ.Privacy
    local stats = HSQ.DB:Guild() and HSQ.DB:Guild().stats or {}
    local rows, total, myRank, myKills = {}, 0, nil, nil
    for _, r in ipairs(Heroes:Board("hk")) do
      -- members who keep their statistics private are not listed
      if not Privacy:Asked(r.name, "stats") then
        local i = #rows + 1
        local s = stats[r.name] or {}
        -- (the game counts ranks from 5: the Hall of Legends shows the same 1 to 14)
        local best = HSQ.Legends and HSQ.Legends.RankNumber and HSQ.Legends.RankNumber(s.pvpRank) or tonumber(s.pvpRank) or 0
        total = total + r.value
        if r.name == me then myRank, myKills = i, r.value end
        rows[i] = person({
          title = string.format("%d. %s", i, r.name),
          line = best > 0 and (L["Highest PvP rank"] .. ": " .. best) or "",
          right = tostring(r.value), selected = r.name == me,
        }, r.name)
      end
    end
    list:SetData(rows)
    fitEmpty(list)

    tiles[1]:Set(total)
    tiles[2]:Set(myRank and ("#" .. myRank) or "-")
    tiles[3]:Set(myKills or "-")
    tiles[4]:Set(#rows)

    local shared = Privacy:Allows("stats")
    aboutText:SetText(L["Each member's game keeps count of their own honorable kills and highest PvP rank. Hearthsquare asks online guildmates for theirs when you open this page, so the ranking fills in as more of them use Hearthsquare."]
      .. "\n\n" .. (shared and L["Your statistics are shared with the guild. You can keep them private in Settings."]
        or L["You keep your statistics private, so you are not in this ranking."])
      .. "\n\n" .. L["Members who keep their statistics private are not listed."])
  end
  HSQ:On("STATS_UPDATED", function() if f:IsVisible() then f:Refresh() end end)
  f:SetScript("OnShow", function() Heroes:Ask(false) end)
end

---------------------------------------------------------------------------
-- The section
---------------------------------------------------------------------------
HSQ.BarracksTabs = HSQ.BarracksTabs or {}
table.insert(HSQ.BarracksTabs, 1, { key = "bounty", label = "Bounty Board", build = bountyTab })

-- Other files add tabs through HSQ.BarracksTabs (the requests board does). The
-- PvP tab is built here now, so an older registration for that key is not used.
local OWN = { pvp = pvpTab }

local function build(body)
  local tabs, builders = {}, {}
  for _, t in ipairs(HSQ.BarracksTabs) do
    if not builders[t.key] then
      tabs[#tabs + 1] = { key = t.key, label = t.label }
      builders[t.key] = OWN[t.key] or t.build
    end
  end
  if not builders.pvp then
    tabs[#tabs + 1] = { key = "pvp", label = "PvP" }
    builders.pvp = pvpTab
  end
  W.TabbedSection(body, tabs, builders, { "LEDGER_CHANGED" })
end

MainWindow:RegisterSection({
  id = "barracks", order = 70, icon = "Interface\\Icons\\INV_Sword_04",
  label = "Barracks", line = "The Bounty Board, contracts and PvP",
  build = build, onShow = function(body) body.Refresh() end,
})
