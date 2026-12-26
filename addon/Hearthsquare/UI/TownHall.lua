-- Town Hall: the news board, guild info (message of the day, information text
-- and the guild family), the guild timeline, the game's guild log, ranks and
-- the guild's town.
-- Every tab is built from the shared page parts: stat tiles on top, cards with
-- rich rows below, and a layout() that runs again whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Util, Theme = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Theme
local News, Info, Families, Towns = HSQ.News, HSQ.GuildInfo, HSQ.Families, HSQ.Towns

local GAP, TILE_H = 10, 52
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local DAY = 86400
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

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

-- A list inside a card: leaves room below for the "N more (scroll)" note and for
-- a row of buttons (bottom = how much to leave).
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

-- Stat tiles in one even row over part of the page's width (the rest is for a button).
local function tilesAcross(parent, tiles, width)
  local tw = math.floor((width - GAP * (#tiles - 1)) / #tiles)
  for i, t in ipairs(tiles) do
    t:ClearAllPoints()
    t:SetSize(math.max(10, tw), TILE_H)
    t:SetPoint("TOPLEFT", parent, "TOPLEFT", (i - 1) * (tw + GAP), 0)
  end
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

-- A row about a guild member: class icon and class-colored name (another
-- picture for names the roster doesn't know). Clicking opens their page.
local function person(row, name, fallback)
  local m = name and HSQ.Members:Get(name)
  if m then row.member = name end -- pointing at the row shows their hover card
  local class = m and m.class
  local MC = HSQ.MemberCard
  if class then
    row.setIcon = function(tex) MC.ClassIcon(tex, class) end
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then row.color = { c.r, c.g, c.b } end
  else
    row.icon = fallback
  end
  if m and not row.onClick then row.onClick = function() MC:Show(name) end end
  return row
end

-- Opens a member's page when the roster knows the name (nil otherwise).
local function openMember(name)
  if name and HSQ.Members:Get(name) then return function() HSQ.MemberCard:Show(name) end end
end

-- What happened, as a picture and a word: for the timeline and the guild log.
-- (the new look paints the great moments; what = the kind of milestone)
local THINGS = { kill = "boss-kill", level = "level-up", promote = "promotion", prof = "profession-master", recipe = "new-recipe",
  rep = "reputation", ["title"] = "title-earned", loot = "rare-loot", wish = "wish-granted", rank = "promotion" }
local function happening(kind)
  if kind == "news" then return icon("megaphone", "INV_Misc_Note_02"), L["News"] end
  if kind == "kill" then return icon("trophy", "INV_Misc_Token_ArgentCrusade"), L["First kill"] end
  if kind == "level" then return icon("star", "Spell_Holy_SurgeOfLight"), L["Level milestone"] end
  if kind == "milestone" then return icon("star", "Spell_Holy_SurgeOfLight"), L["Milestone"] end
  if kind == "join" then return icon("handshake", "INV_Misc_GroupNeedMore"), L["Joined"] end
  if kind == "invite" then return icon("envelope", "INV_Letter_15"), L["Invited"] end
  if kind == "promote" then return icon("laurel", "Spell_ChargePositive"), L["Promoted"] end
  if kind == "demote" then return icon("shield", "Spell_ChargeNegative"), L["Demoted"] end
  if kind == "remove" then return icon("cancel", "Ability_Rogue_Sprint"), L["Removed"] end
  if kind == "quit" or kind == "leave" then return icon("castlegate", "Ability_Rogue_Sprint"), L["Left"] end
  return icon("scroll", "INV_Misc_Note_01"), ""
end

---------------------------------------------------------------------------
-- Pure helpers (no frames): the tabs call these and the tests drive them
---------------------------------------------------------------------------
local Logic = {}
HSQ.TownHallLogic = Logic
local NBSP = "\194\160"

local function classHex(class)
  local c = class and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
  if type(c) ~= "table" or type(c.r) ~= "number" then return nil end
  return string.format("|cff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
end

-- A full name in its class color. The space inside a name never breaks a line.
function Logic.ColoredName(name, class)
  local glued = name:gsub(" ", NBSP)
  local hex = classHex(class)
  return hex and (hex .. glued .. "|r") or glued
end

-- Names (list of { name, class }) as one text that fits `budget` letters, then
-- "+12 more". Returns the text and how many names it shows.
function Logic.MemberLine(list, budget)
  local n = #list
  if n == 0 then return "", 0 end
  local parts, used, shown = {}, 0, 0
  for _, m in ipairs(list) do
    local len = Util.Chars(m.name) + 2
    if shown > 0 and used + len > budget then break end
    parts[#parts + 1] = Logic.ColoredName(m.name, m.class)
    used, shown = used + len, shown + 1
  end
  local text = table.concat(parts, ", ")
  if shown < n then text = text .. ", " .. string.format(L["+%d more"], n - shown) end
  return text, shown
end

-- The guild's members by rank number: online first, then by name.
function Logic.RankMembers(byName)
  local out = {}
  for name, m in pairs(byName or {}) do
    local rank = m.rank
    if type(rank) == "number" then
      local l = out[rank]
      if not l then l = {}; out[rank] = l end
      l[#l + 1] = { name = name, class = m.class, online = m.online and true or false }
    end
  end
  for _, l in pairs(out) do
    table.sort(l, function(a, b)
      if a.online ~= b.online then return a.online end
      local x, y = a.name:lower(), b.name:lower()
      if x ~= y then return x < y end
      return a.name < b.name
    end)
  end
  return out
end

-- Whole rows only: how many rows show at once in `avail` pixels and how high
-- each is. Rows that all fit keep their wanted height (scrolls = false).
function Logic.WholeRows(avail, rowMin, gap, rows)
  if rows <= 0 then return 0, rowMin, false end
  local fits = rows * rowMin + (rows - 1) * gap <= avail
  local n = fits and rows or math.max(1, math.floor((avail + gap) / (rowMin + gap)))
  local h = math.floor((avail + gap) / n) - gap
  return n, math.max(20, h), not fits
end

-- What the right card says about a town. ctx = { members = Members.byName,
-- plates = Towns.PLATES, sections = { { id, label } }, chosenAt = time or nil }.
-- Returns a list of { head, text }.
function Logic.TownFacts(town, ctx)
  local out = {}
  local names, seen = {}, {}
  for _, lm in ipairs(town.landmarks or {}) do
    if lm.name and not seen[lm.name] then
      seen[lm.name] = true
      names[#names + 1] = lm.name
    end
  end
  if #names > 0 then out[#out + 1] = { head = L["Landmarks"], text = table.concat(names, ", ") } end

  local here = {}
  for name, m in pairs(ctx.members or {}) do
    local zone = m.zone
    if m.online and not m.mobile and type(zone) == "string" and not Util.IsSecret(zone) and zone == town.name then
      here[#here + 1] = { name = name, class = m.class }
    end
  end
  table.sort(here, function(a, b) return a.name < b.name end)
  out[#out + 1] = { head = L["In this town now"],
    text = #here == 0 and L["Nobody from the guild is here now."] or (Logic.MemberLine(here, 90)) }

  local spots = ctx.plates and ctx.plates[town.key]
  if spots then
    local on, off = {}, {}
    for _, s in ipairs(ctx.sections or {}) do
      if spots[s.id] then on[#on + 1] = s.label else off[#off + 1] = s.label end
    end
    if #on > 0 then out[#out + 1] = { head = L["Flags fly on these buildings"], text = table.concat(on, ", ") } end
    if #off > 0 then out[#out + 1] = { head = L["On the signpost"], text = table.concat(off, ", ") } end
  else
    out[#out + 1] = { head = L["Flags fly on these buildings"], text = L["Every section stands on its own pavilion here."] }
  end
  if type(ctx.chosenAt) == "number" then
    out[#out + 1] = { head = L["Our town since"], text = date("%d %b %Y", ctx.chosenAt) }
  end
  return out
end

-- The game log as lines to show: an invite is folded into the join that follows
-- it, a run of the same action by the same officer becomes one group line.
-- entries come newest first, as Info:Log gives them. opts.group = true groups;
-- opts.rankBefore(entry) may name a rank held before a promotion or demotion.
local GROUPABLE = { promote = true, demote = true, remove = true, invite = true }
-- One line for a run of count actions by officer a (rank: the rank they moved people to, if known).
local function groupText(kind, a, count, rank)
  local fmt = string.format
  if kind == "promote" then
    if rank then return fmt(L["%s promoted %d members to %s"], a, count, rank) end
    return fmt(L["%s promoted %d members"], a, count)
  elseif kind == "demote" then
    if rank then return fmt(L["%s demoted %d members to %s"], a, count, rank) end
    return fmt(L["%s demoted %d members"], a, count)
  elseif kind == "remove" then
    return fmt(L["%s removed %d members"], a, count)
  end
  return fmt(L["%s invited %d players"], a, count)
end
function Logic.LogRows(entries, opts)
  opts = opts or {}
  local n = #entries
  local gone, inviter = {}, {}
  for i = 1, n do
    local e = entries[i]
    if e.kind == "join" then
      for j = i + 1, n do
        local o = entries[j]
        if o.kind == "invite" and not gone[j] and o.b == e.a then
          gone[j], inviter[i] = true, o.a
          break
        end
      end
    end
  end
  local items = {}
  for i = 1, n do
    if not gone[i] then
      local e = entries[i]
      local line = ""
      if e.kind == "join" then
        if inviter[i] then line = string.format(L["Invited by %s"], inviter[i]) end
      elseif e.kind == "invite" then
        line = L["No join in the log yet"]
      elseif (e.kind == "promote" or e.kind == "demote") and e.rank and e.rank ~= "" then
        local before
        for j = i + 1, n do
          local o = entries[j]
          if (o.kind == "promote" or o.kind == "demote") and o.b == e.b and o.rank and o.rank ~= "" then before = o.rank; break end
        end
        if not before and opts.rankBefore then before = opts.rankBefore(e) end
        if before and before ~= e.rank then line = string.format(L["Was %s"], before) end
      end
      items[#items + 1] = { kind = e.kind, text = e.text, line = line, t = e.t, a = e.a, b = e.b, rank = e.rank,
        about = (e.kind == "join" or e.kind == "quit") and e.a or e.b }
    end
  end
  if not opts.group then return items end
  local out, i = {}, 1
  while i <= #items do
    local it, j = items[i], i
    if GROUPABLE[it.kind] and it.a and it.a ~= "?" then
      while j < #items do
        local nx = items[j + 1]
        if nx.kind == it.kind and nx.a == it.a and nx.rank == it.rank then j = j + 1 else break end
      end
    end
    if j > i then
      local subs = {}
      for k = i, j do subs[#subs + 1] = items[k] end
      local count = #subs
      out[#out + 1] = { kind = it.kind, group = true, count = count, subs = subs, t = it.t, a = it.a, rank = it.rank,
        key = it.kind .. "|" .. it.a .. "|" .. tostring(it.rank) .. "|" .. tostring(it.t),
        text = groupText(it.kind, it.a, count, it.rank),
        line = L["Click to see each one"] }
    else
      out[#out + 1] = it
    end
    i = j + 1
  end
  return out
end

-- Web addresses in a text, each once (at most `max`). Words are cut at spaces
-- only to look for an address: no name is ever split.
function Logic.Links(text, max)
  local out, seen = {}, {}
  for token in tostring(text or ""):gmatch("%S+") do
    local t = token:gsub("^[%(%[<\"']+", "")
    t = t:gsub("[%.,;:!%?%)%]>\"']+$", "")
    local low = t:lower()
    if (low:match("^https?://[%w]") or low:match("^www%.[%w%-]+%.%a%a")) and not seen[low] then
      seen[low] = true
      out[#out + 1] = t
      if #out >= (max or 3) then break end
    end
  end
  return out
end

-- The weekdays the coming events fall on, Monday first. wdayNames[1] = Sunday.
function Logic.RaidDays(events, now, wdayNames)
  local seen, sample = {}, {}
  for _, ev in ipairs(events or {}) do
    local when = ev.when
    if type(when) == "number" and when >= now - 6 * 3600 and when <= now + 28 * DAY then
      local wday = (tonumber(date("%w", when)) or 0) + 1
      seen[wday] = true
      sample[wday] = sample[wday] or when
    end
  end
  local out = {}
  for i = 0, 6 do
    local wday = (i + 1) % 7 + 1 -- Monday (2) ... Sunday (1)
    if seen[wday] then
      local name = type(wdayNames) == "table" and wdayNames[wday]
      if type(name) ~= "string" or name == "" then name = date("%A", sample[wday]) end
      out[#out + 1] = name
    end
  end
  return out
end

-- Members online whose rank has officer rights (isOfficerRank(rank)), by name.
function Logic.OfficersOnline(byName, isOfficerRank)
  local out = {}
  for name, m in pairs(byName or {}) do
    if m.online and type(m.rank) == "number" and isOfficerRank(m.rank) then out[#out + 1] = { name = name, class = m.class } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

-- Makes the mouse wheel move a scroll area by whole rows (step pixels).
local function snapWheel(scroll, getStep)
  scroll:SetScript("OnMouseWheel", function(self, delta)
    local step = getStep()
    local range, at = self:GetVerticalScrollRange(), self:GetVerticalScroll()
    if type(step) ~= "number" or step < 1 or type(range) ~= "number" or type(at) ~= "number" or type(delta) ~= "number" then return end
    local row = math.floor(at / step + 0.5) - (delta > 0 and 1 or -1)
    self:SetVerticalScroll(math.max(0, math.min(range, row * step)))
  end)
end

-- A scrolling area whose scroll bar only shows while there is something to scroll.
local function quietScroll(parent)
  local scroll = W.Scroll(parent)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  return scroll
end

-- Wrapped text that scrolls when it's longer than its card: scroll:SetBody(text).
-- maxWidth keeps lines readable on very wide pages.
local function scrollText(parent, font, maxWidth)
  local scroll = quietScroll(parent)
  local text = wrapped(scroll.child, font or "GameFontHighlight")
  text:SetPoint("TOPLEFT", 0, 0)
  text:SetWidth(200)
  local function measure()
    local h = text:GetStringHeight()
    scroll.child:SetHeight(type(h) == "number" and (h + 12) or 600)
  end
  scroll:HookScript("OnSizeChanged", function(_, w)
    if type(w) ~= "number" then return end
    text:SetWidth(math.max(40, math.min(maxWidth or w, w - 6)))
    measure()
  end)
  function scroll:SetBody(body)
    text:SetText(body or "")
    measure()
  end
  scroll.text = text
  return scroll
end

-- A box for several lines of text, drawn like the kit's other boxes. The
-- edit box is area.box; long text scrolls and follows the cursor.
local function textArea(parent, maxLetters)
  local Skin = HSQ.Skin
  local skinned = Skin and Skin:Enabled()
  local area = CreateFrame("Frame", nil, parent, "BackdropTemplate")
  if skinned then
    Skin:EnsureFonts()
    Skin:Card(area)
  elseif area.SetBackdrop then
    area:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    area:SetBackdropColor(HSQ.Skin:Role("panel", 0.95))
  end
  local scroll = quietScroll(area)
  scroll:SetPoint("TOPLEFT", 10, -8)
  scroll:SetPoint("BOTTOMRIGHT", -(BAR + 4), 8)
  local box = CreateFrame("EditBox", nil, scroll.child)
  box:SetMultiLine(true)
  box:SetAutoFocus(false)
  box:SetFontObject(skinned and "HSQInkBody" or "GameFontHighlight")
  box:SetPoint("TOPLEFT", 0, 0)
  box:SetWidth(200)
  if maxLetters then box:SetMaxLetters(maxLetters) end
  box.cursorOffset, box.cursorHeight = 0, 0 -- read by the game's own scrolling helpers below
  -- the box grows with its text; the scrolling area is at least as tall as what's visible
  local function fit()
    local h, view = box:GetHeight(), scroll:GetHeight()
    if type(h) == "number" and type(view) == "number" then scroll.child:SetHeight(math.max(h, view)) end
  end
  scroll:HookScript("OnSizeChanged", function(_, w)
    if type(w) == "number" then box:SetWidth(math.max(40, w - 4)) end
    fit()
  end)
  box:SetScript("OnSizeChanged", fit)
  box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  box:SetScript("OnTextChanged", function(self)
    fit()
    if _G.ScrollingEdit_OnTextChanged then _G.ScrollingEdit_OnTextChanged(self, scroll) end
  end)
  box:SetScript("OnCursorChanged", function(self, x, y, w, h)
    if _G.ScrollingEdit_OnCursorChanged then _G.ScrollingEdit_OnCursorChanged(self, x, y, w, h) end
  end)
  box:SetScript("OnUpdate", function(self, elapsed)
    if _G.ScrollingEdit_OnUpdate then _G.ScrollingEdit_OnUpdate(self, elapsed, scroll) end
  end)
  -- clicking anywhere in the area starts typing
  area:EnableMouse(true)
  area:SetScript("OnMouseDown", function() box:SetFocus() end)
  area.box, area.scroll = box, scroll
  return area
end

-- Show or hide a control together with its label.
local function showControl(control, shown)
  control:SetShown(shown)
  if control.label then control.label:SetShown(shown) end
end

---------------------------------------------------------------------------
-- News: the board on the left, the picked post (or the editor) beside it
---------------------------------------------------------------------------
local function newsTab(f)
  local can = false
  local mode = "view"          -- "view": the picked post; "form": the editor
  local editing                -- the post being edited in the form (nil = a new one)
  local selectedId, selected   -- the picked post (the newest until another is clicked)
  local shownId                -- the post the reading card last showed
  local pinned = false

  -- the board
  local board = W.Card(f, L["Guild news"])
  local list = W.RichList(board.body, 44)
  list.rightWidth = 50
  list.emptyText = L["No news yet."]
  list.emptySketch = "news"
  HSQ.Help:Anchor("townhall.news.list", board)
  fill(list, board.body)

  -- the picked post, in full
  local reader = W.Card(f)
  HSQ.Help:Anchor("townhall.news.reader", reader)
  local rb = reader.body
  local head = W.Header(rb, "")
  head:SetPoint("TOPLEFT", 2, -8)
  head:SetPoint("RIGHT", rb, "RIGHT", -2, 0)
  head:SetJustifyH("LEFT")
  head:SetWordWrap(true)
  if head.SetMaxLines then head:SetMaxLines(2) end
  local meta = W.Text(rb, "", "GameFontDisableSmall")
  meta:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -4)
  meta:SetPoint("RIGHT", rb, "RIGHT", -2, 0)
  meta:SetWordWrap(false)
  local kit = W.Hall()
  local scene, seal
  if kit then -- a painting over the post, and the guild's seal beside its name
    scene = kit:Scene(rb)
    scene:SetPoint("TOP", 0, 4)
    seal = kit:Seal(rb, 48)
    seal:SetPoint("TOPRIGHT", head, "TOPRIGHT", 2, 6)
    meta:SetPoint("RIGHT", rb, "RIGHT", -56, 0)
  end
  local rule = W.Divider(rb)
  rule:SetPoint("TOPLEFT", meta, "BOTTOMLEFT", -2, -8)
  rule:SetPoint("RIGHT", rb, "RIGHT", 0, 0)
  local story = scrollText(rb)
  story:SetPoint("TOPLEFT", meta, "BOTTOMLEFT", -2, -17)
  story:SetPoint("BOTTOMRIGHT", rb, "BOTTOMRIGHT", -BAR, 0)

  -- the editor (news.post right)
  local form = W.Card(f, L["New post"])
  local fb = form.body
  local fTitle = W.EditBox(fb, 200)
  fTitle:SetPoint("TOPLEFT", 0, -16)
  fTitle:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  fTitle:SetMaxLetters(80)
  W.Label(fb, L["Title"], fTitle)
  local bodyArea = textArea(fb, 1200)
  bodyArea:SetPoint("TOPLEFT", fTitle, "BOTTOMLEFT", 0, -24)
  bodyArea:SetPoint("BOTTOMRIGHT", fb, "BOTTOMRIGHT", 0, 34)
  W.Label(fb, L["Message"], bodyArea)
  local bodyBox = bodyArea.box
  fTitle:SetScript("OnTabPressed", function() bodyBox:SetFocus() end)
  bodyBox:SetScript("OnTabPressed", function() fTitle:SetFocus() end)
  local pinBtn = W.Cycle(fb, 120, { { value = false, label = "Not pinned" }, { value = true, label = "Pinned" } }, function(v) pinned = v end)
  pinBtn:SetPoint("BOTTOMRIGHT", fb, "BOTTOMRIGHT", 0, 0)
  local saveBtn = W.Button(fb, L["Post"], 90, function()
    local t = Util.Trim(fTitle:GetText() or "")
    if t == "" then HSQ:Print(L["Give the post a title."]) return end
    local post = { id = editing and editing.id, created = editing and editing.created, title = t, body = bodyBox:GetText() or "", pinned = pinned or nil }
    local ok, why = News:Save(post)
    if ok then
      mode, editing, selectedId = "view", nil, post.id
      HSQ:Print(L["Posted to the news board."])
      f:Refresh()
    else
      HSQ:Print(L["Couldn't post: "] .. tostring(why))
    end
  end, "crimson")
  saveBtn:SetPoint("BOTTOMLEFT", 0, 0)
  local cancelBtn = W.Button(fb, L["Cancel"], 90, function() mode, editing = "view", nil; f:Refresh() end, "stone")
  cancelBtn:SetPoint("LEFT", saveBtn, "RIGHT", 6, 0)

  local function openForm(post)
    editing, mode = post, "form"
    form:SetTitle(post and L["Edit post"] or L["New post"])
    fTitle:SetText(post and post.title or "")
    bodyBox:SetText(post and post.body or "")
    bodyBox:SetCursorPosition(0)
    pinned = post and post.pinned and true or false
    pinBtn:SetValue(pinned)
    f:Refresh()
  end
  local newBtn = W.Button(board.body, L["New post"], 120, function() openForm(nil) end, "crimson")
  newBtn:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("townhall.news.new", newBtn)
  local editBtn = W.Button(rb, L["Edit post"], 110, function() if selected then openForm(selected) end end, "stone")
  editBtn:SetPoint("BOTTOMLEFT", 0, 0)
  local delBtn = W.Button(rb, L["Delete post"], 110, function()
    local post = selected
    if not post then return end
    W.Confirm("HSQ_DEL_NEWS", string.format(L["Delete \"%s\"?"], post.title), function()
      News:Delete(post.id)
      if selectedId == post.id then selectedId = nil end
    end)
  end, "quiet")
  delBtn:SetPoint("LEFT", editBtn, "RIGHT", 6, 0)

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- with no posts yet (and no editor open) the board takes the whole page
    local alone = mode ~= "form" and not selected
    local leftW = alone and w or math.floor((w - GAP) * 0.42)
    place(board, f, 0, 0, leftW, h)
    fill(list, board.body, can and 44 or 12)
    local x, rightW = leftW + GAP, w - leftW - GAP
    place(reader, f, x, 0, rightW, h)
    place(form, f, x, 0, rightW, h)
    story:SetPoint("BOTTOMRIGHT", rb, "BOTTOMRIGHT", -BAR, can and 34 or 0)
    if scene then
      local inner = rightW - 24
      local picH = math.floor(math.min(inner * 0.42, h * 0.40))
      scene:Show2(selected and kit.NewsScene(selected.title, selected.body) or HSQ.Skin:Path("scene-townhall"), inner, picH)
      head:SetPoint("TOPLEFT", 2, -(picH + 4))
      head:SetPoint("RIGHT", rb, "RIGHT", -56, 0)
      seal:ClearAllPoints(); seal:SetPoint("TOPRIGHT", 0, -picH)
    end
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    can = HSQ.Permissions:Can("news.post") and true or false
    if not can then mode, editing = "view", nil end
    local posts = News:Posts()
    selected = nil
    for _, p in ipairs(posts) do if p.id == selectedId then selected = p end end
    selected = selected or posts[1] -- the newest (or pinned) post unless another was clicked
    selectedId = selected and selected.id or nil
    layout()
    form:SetShown(mode == "form")
    reader:SetShown(mode ~= "form" and selected ~= nil)
    newBtn:SetShown(can); editBtn:SetShown(can); delBtn:SetShown(can)

    -- a post you can see in full counts as read
    if selected and mode ~= "form" and not News:IsRead(selected) then News:MarkRead(selected) end

    local rows = {}
    for _, p in ipairs(posts) do
      local unread = not News:IsRead(p)
      local pic
      -- the word "New" says what is unread: one picture for a post, a pin for a pinned one
      if p.pinned then pic = icon("pin", "INV_Misc_Note_01")
      else pic = icon("scroll", "INV_Misc_Note_02") end
      rows[#rows + 1] = {
        icon = pic, title = p.title or "",
        line = (p.author or "?") .. DOT .. date("%d %b", p.t) .. (p.pinned and (DOT .. L["pinned"]) or ""),
        right = unread and L["New"] or "",
        selected = p.id == selectedId,
        onClick = function() selectedId = p.id; f:Refresh() end,
      }
    end
    list:SetData(rows)
    fitEmpty(list)

    if selected then
      head:SetText(selected.title or "")
      meta:SetText(string.format(L["by %s, %s"], selected.author or "?", date("%d %b %Y %H:%M", selected.t))
        .. (selected.pinned and (DOT .. L["pinned"]) or ""))
      story:SetBody(selected.body or "")
      if shownId ~= selected.id then shownId = selected.id; story:SetVerticalScroll(0) end
    end
  end
end

---------------------------------------------------------------------------
-- Guild info: message of the day, the information text and the guild family
---------------------------------------------------------------------------
local function infoTab(f)
  local dirty = false            -- the message box holds typing that isn't saved yet
  local editing = false          -- the guild information is open for editing
  local pending, pendingUntil    -- text just saved, shown until the game hands it back
  local canM, canT, gm, cfg = false, false, false, nil
  local famW = 0                 -- width inside the family card (set by layout)
  local links, infoBody = {}, "" -- web addresses found in the information, and the text shown

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members"]),
    W.StatTile(f, icon("tankard", "INV_Misc_GroupNeedMore"), L["Online now"]),
    W.StatTile(f, icon("crown", "INV_Crown_01"), L["Guild Master"]),
    W.StatTile(f, icon("house", "INV_Misc_Map_01"), L["Our town"]),
  }

  -- message of the day
  local motdCard = W.Card(f, L["Message of the day"])
  HSQ.Help:Anchor("townhall.info.motd", motdCard)
  local mb = motdCard.body
  local motdText = wrapped(mb, "GameFontHighlight")
  motdText:SetPoint("TOPLEFT", 0, 0)
  motdText:SetPoint("BOTTOMRIGHT", mb, "BOTTOMRIGHT", 0, 0)
  local motd = W.EditBox(mb, 200)
  motd:SetMaxLetters(255)
  local saveMotd = W.Button(mb, L["Save"], 70, function()
    if Info:SetMOTD(motd:GetText() or "") then
      dirty = false
      motd:ClearFocus()
      HSQ:Print(L["Message of the day saved."])
    end
  end, "crimson")
  saveMotd:SetPoint("BOTTOMRIGHT", mb, "BOTTOMRIGHT", 0, 0)
  motd:SetPoint("BOTTOMLEFT", 0, 1)
  motd:SetPoint("RIGHT", saveMotd, "LEFT", -6, 0)
  W.Label(mb, L["New message"], motd)
  motd:SetScript("OnTextChanged", function(_, typed) if typed then dirty = true end end)
  motd:SetScript("OnEscapePressed", function(self)
    dirty = false
    self:SetText(Info:MOTD())
    self:ClearFocus()
  end)

  -- guild information: read it, or (with the game's permission) edit it
  local kit = W.Hall()
  local infoCard = W.Card(f, kit and L["Guild charter"] or L["Guild information"])
  if kit then kit:Seal(infoCard, 56):SetPoint("BOTTOMRIGHT", -16, 12) end
  HSQ.Help:Anchor("townhall.info.guild", infoCard)
  local ib = infoCard.body
  local infoRead = scrollText(ib, "GameFontHighlight", 640)
  infoRead:SetPoint("TOPLEFT", 0, 0)
  infoRead:SetPoint("BOTTOMRIGHT", ib, "BOTTOMRIGHT", -BAR, 0)
  local infoArea = textArea(ib, 500)
  infoArea:SetPoint("TOPLEFT", 0, 0)
  infoArea:SetPoint("BOTTOMRIGHT", ib, "BOTTOMRIGHT", 0, 34)
  local function infoText()
    local now = Info:Text()
    if pending and (now == pending or Util.Now() > pendingUntil) then pending = nil end
    return pending or now
  end
  local editBtn = W.Button(ib, L["Edit"], 90, function()
    editing = true
    infoArea.box:SetText(infoText())
    infoArea.box:SetCursorPosition(0)
    f:Refresh()
    infoArea.box:SetFocus()
  end, "stone")
  editBtn:SetPoint("BOTTOMLEFT", 0, 0)
  local saveText = W.Button(ib, L["Save guild info"], 140, function()
    local text = infoArea.box:GetText() or ""
    if Info:SetText(text) then
      pending, pendingUntil = text, Util.Now() + 30
      editing = false
      HSQ:Print(L["Guild information saved."])
      f:Refresh()
    end
  end, "crimson")
  saveText:SetPoint("BOTTOMLEFT", 0, 0)
  local cancelText = W.Button(ib, L["Cancel"], 90, function() editing = false; f:Refresh() end, "stone")
  cancelText:SetPoint("LEFT", saveText, "RIGHT", 6, 0)

  -- each web address of the information as a small box to copy it from
  local linkRows = {}
  local function linkRow(i)
    local r = linkRows[i]
    if r then return r end
    r = {}
    r.box = W.LinkBox(ib, 200)
    r.box:SetScript("OnEditFocusGained", function(self) if self.HighlightText then self:HighlightText() end end)
    r.box:SetScript("OnTextChanged", function(self, typed)
      if typed and r.url then
        self:SetText(r.url)
        if self.HighlightText then self:HighlightText() end
      end
    end)
    r.caption = W.Text(ib, L["Copy link"], "GameFontDisableSmall")
    r.caption:SetPoint("LEFT", r.box, "RIGHT", 8, 0)
    r.caption:SetWordWrap(false)
    linkRows[i] = r
    return r
  end

  -- "Good to know": raid days, the loot rule and the officers online, in one place
  local goodCard = W.Card(f, L["Good to know"])
  HSQ.Help:Anchor("townhall.info.good", goodCard)
  local goodText = scrollText(goodCard.body, "GameFontHighlight", 640)
  goodText:SetPoint("TOPLEFT", 0, 0)
  goodText:SetPoint("BOTTOMRIGHT", goodCard.body, "BOTTOMRIGHT", -BAR, 0)
  local function goodToKnow()
    local head = Theme:PageHex("heading")
    local parts = {}
    local days = {}
    if HSQ.Events and HSQ.Events.Upcoming then
      local ok, events = pcall(HSQ.Events.Upcoming, HSQ.Events)
      if ok and type(events) == "table" then days = Logic.RaidDays(events, Util.Now(), _G.CALENDAR_WEEKDAY_NAMES) end
    end
    parts[#parts + 1] = head .. L["Raid days"] .. "|r\n" .. (#days > 0 and table.concat(days, ", ") or L["No events planned yet."])
    local rule
    local Charter = HSQ.Charter
    if Charter and Charter.ForTeam then
      local okTeam, team = pcall(function() return HSQ.Teams and HSQ.Teams:Default() end)
      local okRule, text = pcall(function()
        local charter = Charter:ForTeam(okTeam and team or nil)
        local last = charter and charter.rules and charter.rules[#charter.rules]
        return last and Charter.Describe(last) or nil
      end)
      if okRule and type(text) == "string" and text ~= "" then rule = text end
    end
    parts[#parts + 1] = head .. L["Loot rule"] .. "|r\n" .. (rule or L["Open roll"])
    local P = HSQ.Permissions
    local function officerRank(rank)
      if rank == 0 then return true end
      for _, right in ipairs(P.RIGHTS) do
        if right.id ~= "rights.edit" and P:RankHas(rank, right.id) then return true end
      end
      return false
    end
    local officers = Logic.OfficersOnline(HSQ.Members.byName, officerRank)
    parts[#parts + 1] = head .. L["Officers online now"] .. "|r\n"
      .. (#officers > 0 and (Logic.MemberLine(officers, 140)) or L["No officers online now."])
    return table.concat(parts, "\n\n")
  end

  -- guild family: what it is, what this guild shares, family events and standings
  local famCard = W.Card(f, L["Guild family"])
  HSQ.Help:Anchor("townhall.info.family", famCard)
  local fam = famCard.body
  local famText = wrapped(fam)
  famText:SetPoint("TOPLEFT", 0, 0)
  famText:SetWidth(200)
  local YESNO = { { value = true, label = "Shared" }, { value = false, label = "Not shared" } }
  local function choice(caption, options, key)
    local dd = W.Cycle(fam, 130, options, function(v) Families:SetOptions({ [key] = v }) end)
    W.Label(fam, caption, dd)
    dd.key = key
    return dd
  end
  local dds = {
    choice(L["Combined chat"], YESNO, "chat"), choice(L["Raids and calendar"], YESNO, "events"),
    choice(L["Points"], Families.POINTS, "points"), choice(L["Town"], Families.TOWN, "town"),
  }
  local famList = W.RichList(fam, 36)
  famList.rightWidth = 110
  famList.emptyText = L["Family standings appear once the guilds share their points."]
  famList.emptySketch = "book"
  local setCode = W.Button(fam, L["Set family code"], 140, function()
    HSQ.MemberCard.AskText("HSQ_FAMILY", L["Family code (share it privately with the other guilds' Guild Masters, at least 6 characters):"], "", function(code)
      code = Util.Trim(code or "")
      if #code >= 6 then Families:SetCode(code) else HSQ:Print(L["The code needs at least 6 characters."]) end
    end)
  end, "crimson")
  setCode:SetPoint("BOTTOMLEFT", 0, 0)
  local leave = W.Button(fam, L["Leave family"], 120, function()
    W.Confirm("HSQ_LEAVEFAM", L["Leave the guild family?"], function() Families:Leave() end)
  end, "quiet")
  leave:SetPoint("LEFT", setCode, "RIGHT", 6, 0)

  -- inside the family card: the text, then the choices (two or four in a row), then the list
  local function arrangeFamily()
    if famW < 10 then return end
    famText:SetWidth(famW)
    if not cfg then return end
    local th = famText:GetStringHeight()
    if type(th) ~= "number" then th = 40 end
    local cols = famW >= 4 * 130 + 3 * 8 and 4 or 2
    local dw = math.floor((famW - 8 * (cols - 1)) / cols)
    local y = th + 10 + 16
    for i, dd in ipairs(dds) do
      dd:ClearAllPoints()
      dd:SetPoint("TOPLEFT", fam, "TOPLEFT", ((i - 1) % cols) * (dw + 8), -(y + math.floor((i - 1) / cols) * 48))
      dd:SetWidth(dw)
    end
    local top = y + (math.ceil(#dds / cols) - 1) * 48 + 24 + 10
    famList:ClearAllPoints()
    famList:SetPoint("TOPLEFT", fam, "TOPLEFT", 0, -top)
    famList:SetPoint("BOTTOMRIGHT", fam, "BOTTOMRIGHT", 0, gm and 44 or 12)
    fitEmpty(famList, famW)
  end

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
    local half = math.floor((w - GAP) / 2)
    local rightW = w - half - GAP
    -- (the new look: message and charter at the left, good to know and the family at the right)
    local motdH = math.max(canM and 150 or 124, math.min(190, math.floor(rest * 0.36)))
    place(motdCard, f, 0, top, half, motdH)
    -- in a family its card takes the right half; the information and "Good to know" sit under the message
    local lw = cfg and half or w
    if kit then
      lw = half
      local famH = cfg and math.floor(math.max(230, rest * 0.58)) or motdH
      place(goodCard, f, half + GAP, top, rightW, rest - famH - GAP)
      place(famCard, f, half + GAP, top + rest - famH, rightW, famH)
    elseif cfg then
      place(famCard, f, half + GAP, top, rightW, rest)
    else
      place(famCard, f, half + GAP, top, rightW, motdH)
    end
    -- the information card is as tall as its text (and links, and its button); "Good to know" takes the rest
    local nl = editing and 0 or #links
    local linksH = nl > 0 and (nl * 26 + 4) or 0
    local btnH = canT and 34 or 0
    local colTop, colH = top + motdH + GAP, rest - motdH - GAP
    local tw = math.max(40, math.min(640, lw - 24 - BAR - 6))
    infoRead.text:SetWidth(tw)
    infoRead:SetBody(infoBody)
    local th = infoRead.text:GetStringHeight()
    if type(th) ~= "number" then th = 60 end
    local minH = 36 + 40 + linksH + btnH + 10
    local infoH = math.max(minH, math.min(36 + th + 12 + linksH + btnH + 10, colH - GAP - 90))
    local showGood = not editing and colH - infoH - GAP >= 70
    if not showGood or kit then infoH = colH end
    place(infoCard, f, 0, colTop, lw, infoH)
    goodCard:SetShown(showGood or kit ~= nil)
    if showGood and not kit then place(goodCard, f, 0, colTop + infoH + GAP, lw, colH - infoH - GAP) end
    for i, row in ipairs(linkRows) do
      local shown = i <= nl
      row.box:SetShown(shown)
      row.caption:SetShown(shown)
      if shown then
        row.box:ClearAllPoints()
        row.box:SetPoint("BOTTOMLEFT", ib, "BOTTOMLEFT", 0, btnH + (nl - i) * 26)
        row.box:SetWidth(math.max(80, math.min(360, lw - 24 - 110)))
      end
    end
    motdText:SetPoint("BOTTOMRIGHT", mb, "BOTTOMRIGHT", 0, canM and 52 or 0)
    infoRead:SetPoint("BOTTOMRIGHT", ib, "BOTTOMRIGHT", -BAR, btnH + linksH)
    famW = rightW - 24
    arrangeFamily()
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    cfg = Families:Config()
    gm = HSQ.Permissions:Can("rights.edit") and true or false
    canM, canT = Info:CanEditMOTD() and true or false, Info:CanEditText() and true or false
    if not canT then editing = false end
    local text = infoText()
    infoBody = text ~= "" and text or L["No guild information yet."]
    links = Logic.Links(text, 3)
    for i, url in ipairs(links) do
      local row = linkRow(i)
      row.url = url
      row.box:SetText(url)
      row.box:SetCursorPosition(0)
    end
    layout()

    -- the guild at a glance
    local M = HSQ.Members
    tiles[1]:Set(M.count or 0)
    tiles[2]:Set(M.online or 0)
    local master
    for name, m in pairs(M.byName or {}) do
      if m.rank == 0 and (not master or name < master) then master = name end
    end
    tiles[3]:Set(master or "-")
    tiles[4]:Set(HSQ.Town:Current().name)

    -- message of the day
    local message = Info:MOTD()
    motdText:SetText(message ~= "" and message or L["No message of the day."])
    showControl(motd, canM)
    saveMotd:SetShown(canM)
    if canM and not dirty and not motd:HasFocus() then motd:SetText(message) end

    -- guild information
    goodText:SetBody(goodToKnow())
    infoRead:SetShown(not editing)
    infoArea:SetShown(editing)
    editBtn:SetShown(canT and not editing)
    saveText:SetShown(editing); cancelText:SetShown(editing)

    -- guild family
    if cfg then
      famText:SetText(Theme:PageHex("heading") .. L["Your guild is in a family."] .. "|r "
        .. L["Members' Hearthsquare joins a hidden family channel. Below, the Guild Master picks what the guilds share."])
    else
      famText:SetText(Theme:PageHex("heading") .. L["For guilds that play together. Skip this if you have one guild."] .. "|r\n" .. L["A guild family links several guilds as one community: combined chat and shared events. Each Guild Master enters the same family code."])
    end
    for _, dd in ipairs(dds) do
      showControl(dd, cfg ~= nil)
      if cfg then
        local v = cfg[dd.key]
        if v == nil then v = (dd.key == "chat" or dd.key == "events") and true or "off" end
        dd:SetValue(v)
        dd:SetEnabled(gm)
      end
    end
    local rows = {}
    if cfg then
      -- the other guilds' events first, then everyone's standings
      local calendar = icon("calendar", "INV_Misc_PocketWatch_01")
      local events = {}
      for guild, evs in pairs(Families.events) do
        for _, ev in ipairs(evs) do events[#events + 1] = { guild = guild, title = ev.title or "?", when = ev.when } end
      end
      table.sort(events, function(a, b)
        if (a.when or 0) ~= (b.when or 0) then return (a.when or 0) < (b.when or 0) end
        if a.guild ~= b.guild then return a.guild < b.guild end
        return a.title < b.title
      end)
      for _, ev in ipairs(events) do
        rows[#rows + 1] = { icon = calendar, title = ev.title, line = L["Family events"] .. DOT .. ev.guild, right = W.When(ev.when) }
      end
      if #events == 0 then rows[1] = { icon = calendar, title = L["Family events"], line = L["None shared yet."] } end
      local people = icon("people", "INV_Misc_GroupNeedMore")
      for _, r in ipairs(Families:Standings()) do
        rows[#rows + 1] = person({
          title = r.name, line = r.guild,
          right = L["Warmarks"] .. " " .. math.floor((r.wm or 0) + 0.5) .. "\n" .. L["Crowns"] .. " " .. math.floor((r.crowns or 0) + 0.5),
        }, r.name, people)
      end
    end
    famList:SetShown(cfg ~= nil)
    famList:SetData(rows)
    setCode:SetShown(gm)
    setCode:SetStyle(cfg and "stone" or "crimson")
    leave:SetShown(gm and cfg ~= nil)
    arrangeFamily()
  end
end

---------------------------------------------------------------------------
-- Timeline: the guild's story, newest first
---------------------------------------------------------------------------
local function timelineTab(f)
  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members"]),
    W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["Joined (30 days)"]),
    W.StatTile(f, icon("castlegate", "Ability_Rogue_Sprint"), L["Left (30 days)"]),
    W.StatTile(f, icon("trophy", "INV_Misc_Token_ArgentCrusade"), L["First kills"]),
  }
  HSQ.Help:Anchor("townhall.timeline.tiles", tiles[1], tiles[4])
  local card = W.Card(f, L["Timeline"])
  local list = W.RichList(card.body, 40)
  list.rightWidth = 90
  list.emptyText = L["The guild's story fills in here: first kills, news, new members, level-ups."]
  HSQ.Help:Anchor("townhall.timeline.list", list)
  fill(list, card.body)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    place(card, f, 0, top, w, h - top)
    fitEmpty(list, w - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local now = Util.Now()
    local joined, left, kills = 0, 0, 0
    for _, e in ipairs(HSQ.History:Events()) do
      if e.t and now - e.t <= 30 * DAY then
        if e.k == "join" then joined = joined + 1 elseif e.k == "leave" then left = left + 1 end
      end
    end

    -- the same moment for the same person on the same day is told once
    local rows, seen = {}, {}
    for _, x in ipairs(News:Timeline()) do
      if x.kind == "kill" then kills = kills + 1 end
      local text = tostring(x.text or "")
      local key = (x.t and date("%Y-%m-%d", x.t) or "") .. "\n" .. tostring(x.kind) .. "\n" .. text
      local row = seen[key]
      if row then
        row.times = row.times + 1
        row.title = string.format(L["%s (%d times)"], text, row.times)
      else
        local pic, word = happening(x.kind)
        pic = THINGS[x.what or x.kind] and W.Thing(THINGS[x.what or x.kind]) or pic
        row = { times = 1, icon = pic, title = text, line = word, right = x.t and date("%d %b %Y", x.t) or "" }
        -- (the member it is about: a full name has a space in it, so not "the first word")
        if x.kind == "join" or x.kind == "level" then row.onClick = openMember(x.name or text:match("^(%S+)")) end
        if x.kind == "milestone" and x.name then row.onClick = openMember(x.name) end
        if x.t then row.tooltip = { title = text, body = W.When(x.t) } end
        seen[key] = row
        rows[#rows + 1] = row
      end
    end
    tiles[1]:Set(HSQ.Members.count or 0)
    tiles[2]:Set(joined)
    tiles[3]:Set(left)
    tiles[4]:Set(kills)
    list:SetData(rows)
    fitEmpty(list)
  end
end

---------------------------------------------------------------------------
-- Guild log: the game's own log of invites, joins, promotions and goodbyes
---------------------------------------------------------------------------
-- The rank a member held before a promotion or demotion, from the roster
-- history this PC keeps (nil when it never saw the change).
local function rankHeldBefore(e)
  if not (HSQ.History and HSQ.History.Events and e.b and e.rank) then return nil end
  local names = HSQ.Members:RankNames()
  local to
  for r, name in pairs(names) do if name == e.rank then to = r end end
  if to == nil then return nil end
  local best, bestGap
  for _, ev in ipairs(HSQ.History:Events(e.b)) do
    if (ev.k == "promote" or ev.k == "demote") and ev.to == to and type(ev.f) == "number" and names[ev.f] then
      local gap = math.abs((ev.t or 0) - (e.t or 0))
      if gap <= 3 * DAY and (not bestGap or gap < bestGap) then best, bestGap = names[ev.f], gap end
    end
  end
  return best
end

local function logTab(f)
  local opened = {}   -- groups the player opened, by key
  local tiles = {
    W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["Joined"]),
    W.StatTile(f, icon("castlegate", "Ability_Rogue_Sprint"), L["Left"]),
    W.StatTile(f, icon("laurel", "Spell_ChargePositive"), L["Promoted"]),
    W.StatTile(f, icon("shield", "Spell_ChargeNegative"), L["Demoted"]),
  }
  local card = W.Card(f, L["Guild log"])
  local list = W.RichList(card.body, 40)
  list.rightWidth = 90
  list.emptyText = L["Click Refresh to load the guild log from the game."]
  HSQ.Help:Anchor("townhall.log.list", list)
  fill(list, card.body)
  -- search and Refresh sit in the card's heading
  local refresh = W.Button(card, L["Refresh"], 90, function() Info:RequestLog() end, "stone")
  refresh:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -7)
  HSQ.Help:Anchor("townhall.log.refresh", refresh)
  local search = W.SearchBox(card, 200, L["Search the guild log"], function() f:Refresh() end)
  search:SetPoint("RIGHT", refresh, "LEFT", -6, 0)
  HSQ.Help:Anchor("townhall.log.search", search)
  card.title:SetPoint("RIGHT", search, "LEFT", -8, 0)
  card.title:SetWordWrap(false)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    place(card, f, 0, top, w, h - top)
    search:SetWidth(math.max(120, math.min(260, math.floor(w * 0.33))))
    fitEmpty(list, w - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local query = Util.Trim(search:GetText() or "")
    local all = Info:Log("")
    local joined, left, up, down = 0, 0, 0, 0
    for _, x in ipairs(all) do
      if x.kind == "join" then joined = joined + 1
      elseif x.kind == "quit" or x.kind == "remove" then left = left + 1
      elseif x.kind == "promote" then up = up + 1
      elseif x.kind == "demote" then down = down + 1 end
    end
    tiles[1]:Set(joined)
    tiles[2]:Set(left)
    tiles[3]:Set(up)
    tiles[4]:Set(down)

    -- the lines to show: invites folded into joins, runs of one action grouped
    -- (not while searching, so every matching line shows on its own)
    local items = Logic.LogRows(all, { group = query == "", rankBefore = rankHeldBefore })
    if query ~= "" then
      local q, kept = query:lower(), {}
      for _, it in ipairs(items) do
        if it.text:lower():find(q, 1, true) or it.line:lower():find(q, 1, true) then kept[#kept + 1] = it end
      end
      items = kept
    end
    local rows = {}
    local function single(x, indent)
      local pic = happening(x.kind)
      -- clicking opens the page of the member it happened to
      return { icon = pic, title = indent and ("\194\183 " .. x.text) or x.text, line = x.line,
        right = date("%d %b %Y", x.t), onClick = openMember(x.about) }
    end
    for _, x in ipairs(items) do
      if x.group then
        local pic = happening(x.kind)
        local key = x.key
        rows[#rows + 1] = { icon = pic, title = x.text, line = opened[key] and L["Click to hide them"] or x.line,
          right = date("%d %b %Y", x.t), onClick = function() opened[key] = not opened[key] or nil; f:Refresh() end }
        if opened[key] then
          for _, sub in ipairs(x.subs) do rows[#rows + 1] = single(sub, true) end
        end
      else
        rows[#rows + 1] = single(x)
      end
    end
    list:SetData(rows)
    fitEmpty(list)
  end
  HSQ:On("GUILD_LOG_UPDATED", function() if f:IsVisible() then f:Refresh() end end)
  f:SetScript("OnShow", function() Info:RequestLog() end)
end

---------------------------------------------------------------------------
-- Ranks: a card for each rank with how many hold it and what it may do
---------------------------------------------------------------------------
local RANK_W, RANK_MIN, RANK_MAX = 280, 100, 130

local function ranksTab(f)
  local canEdit = false
  local ranks = {}     -- Info:Ranks() with each rank's rights in words (set by Refresh)
  local members = {}   -- the members of each rank, by rank number (set by Refresh)
  local total = 0
  local cardW = RANK_W -- width of one card (set by layout)
  local rowStep = RANK_MIN + GAP

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Members"]),
    W.StatTile(f, icon("crown", "INV_Crown_01"), L["Ranks"]),
    W.StatTile(f, icon("shield", "INV_Shield_06"), L["With officer rights"]),
  }
  local open = W.Button(f, L["Change rights"], 130, function() MainWindow:Open("rights") end, "stone")
  open:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -14)
  HSQ.Help:Anchor("townhall.ranks.tiles", tiles[1], tiles[3])
  HSQ.Help:Anchor("townhall.ranks.change", open)
  local scroll = quietScroll(f)
  HSQ.Help:Anchor("townhall.ranks.cards", scroll)
  snapWheel(scroll, function() return rowStep end)
  local empty = W.Text(f, L["Nothing here yet."], "GameFontDisable", "CENTER")
  empty:SetPoint("TOP", f, "TOP", 0, -(TILE_H + GAP + 40))

  -- a low card: the rank's name, how many hold it, who they are, what it may do
  local cards = {}
  local function rankCard(i)
    local c = cards[i]
    if c then return c end
    c = W.Card(scroll.child)
    c.title = W.Text(c, "", "GameFontNormal", nil, true)
    if HSQ.Skin then c.title:SetTextColor(HSQ.Skin:Color(c, "heading")) end
    c.title:SetPoint("TOPLEFT", 12, -8)
    c.mine = W.Text(c, "", "GameFontDisableSmall", "RIGHT")
    c.mine:SetPoint("TOPRIGHT", c, "TOPRIGHT", -12, -9)
    c.title:SetPoint("RIGHT", c.mine, "LEFT", -6, 0)
    c.title:SetWordWrap(false)
    if W.Hall() then
      c.shield = c:CreateTexture(nil, "ARTWORK")
      c.shield:SetSize(22, 22)
      c.shield:SetPoint("TOPLEFT", 10, -5)
      c.title:SetPoint("TOPLEFT", 36, -8)
    end
    c.meter = W.Meter(c, 100, 14)
    c.meter:SetPoint("TOPLEFT", c, "TOPLEFT", 12, -28)
    c.meter:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.people = wrapped(c, "GameFontHighlightSmall")
    c.people:SetSpacing(1)
    c.people:SetPoint("TOPLEFT", c.meter, "BOTTOMLEFT", 0, -5)
    c.people:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    if c.people.SetMaxLines then c.people:SetMaxLines(2) end
    c.rights = W.Text(c, "", "GameFontDisableSmall")
    c.rights:SetPoint("BOTTOMLEFT", c, "BOTTOMLEFT", 12, 8)
    c.rights:SetPoint("RIGHT", c, "RIGHT", -12, 0)
    c.rights:SetWordWrap(false)
    -- the whole list of rights on hover
    c:EnableMouse(true)
    c:SetScript("OnEnter", function(self)
      if not self.tipTitle then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.tipTitle, 1, 0.82, 0)
      if self.tipBody then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cards[i] = c
    return c
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    tilesAcross(f, tiles, canEdit and (w - 130 - GAP) or w)
    local top = TILE_H + GAP
    local avail = math.max(RANK_MIN, h - top)
    local n = #ranks
    empty:SetShown(n == 0)
    if n == 0 then
      place(scroll, f, 0, top, w, avail)
      return
    end
    -- as many columns as fit; whole rows only, and the page scrolls by a row when they cannot all show
    local function grid(sw)
      local cols = math.max(1, math.min(n, math.floor((sw + GAP) / (RANK_W + GAP))))
      return cols, math.ceil(n / cols)
    end
    local sw = w
    local cols, rows = grid(sw)
    local _, ch, scrolls = Logic.WholeRows(avail, RANK_MIN, GAP, rows)
    if scrolls then
      sw = w - BAR
      cols, rows = grid(sw)
      _, ch, scrolls = Logic.WholeRows(avail, RANK_MIN, GAP, rows)
    end
    if not scrolls then ch = math.min(RANK_MAX, ch) end
    local cw = math.floor((sw - GAP * (cols - 1)) / cols)
    cardW, rowStep = cw, ch + GAP
    place(scroll, f, 0, top, sw, avail)
    scroll.child:SetHeight(rows * ch + (rows - 1) * GAP)
    for i = 1, n do
      place(rankCard(i), scroll.child, ((i - 1) % cols) * (cw + GAP), math.floor((i - 1) / cols) * (ch + GAP), cw, ch)
    end
  end

  local function paint()
    local mine = HSQ.Members:MyRank()
    -- how many letters of names fit on the two lines of a card
    local budget = math.max(12, math.floor((cardW - 24) / 6.5) * 2 - 10)
    for i, r in ipairs(ranks) do
      local c = rankCard(i)
      c:SetTitle(r.name)
      if c.shield then c.shield:SetTexture(HSQ.HallKit.RankShield(r.rank)) end
      c.mine:SetText(r.rank == mine and L["Your rank"] or "")
      local share = total > 0 and r.count / total or 0
      c.meter:Set(share, string.format(L["%d of %d"], r.count, total) .. string.format("  (%d%%)", math.floor(share * 100 + 0.5)))
      local who = members[r.rank] or {}
      c.people:SetText(#who > 0 and (Logic.MemberLine(who, budget)) or L["Nobody holds this rank yet."])
      local words, full
      if r.rank == 0 then
        words, full = L["Everything"], L["Everything"]
      elseif #r.rights == 0 then
        words, full = L["Member rights only"], L["Member rights only"]
      else
        words = Util.Plural(#r.rights, L["1 right"], L["%d rights"])
        full = table.concat(r.rights, "\n")
      end
      c.rights:SetText(words)
      c.tipTitle, c.tipBody = r.name, full
      c:Show()
    end
    for i = #ranks + 1, #cards do cards[i]:Hide() end
  end
  f:SetScript("OnSizeChanged", function() layout(); paint() end)

  function f:Refresh()
    local P = HSQ.Permissions
    canEdit = P:Can("rights.edit") and true or false
    ranks = Info:Ranks()
    members = Logic.RankMembers(HSQ.Members.byName)
    total = 0
    local holders = 0
    for _, r in ipairs(ranks) do
      total = total + r.count
      r.rights = {}
      if r.rank ~= 0 then
        for _, right in ipairs(P.RIGHTS) do
          if right.id ~= "rights.edit" and P:RankHas(r.rank, right.id) then r.rights[#r.rights + 1] = L[right.label] end
        end
      end
      if r.rank == 0 or #r.rights > 0 then holders = holders + r.count end
    end
    layout()
    paint()
    tiles[1]:Set(total)
    tiles[2]:Set(#ranks)
    tiles[3]:Set(holders)
    open:SetShown(canEdit)
  end
end

---------------------------------------------------------------------------
-- Town: a gallery of the towns a guild may call home, and the picked one
---------------------------------------------------------------------------
local function townKind(t)
  if t.kind == "capital" then return L["Capital"] end
  if t.faction == "Neutral" then return L["Neutral town"] end
  return L["Town"]
end

-- A town's painted picture, cropped to the frame's shape (plates are 3:2), with
-- an optional caption along its bottom edge. Towns without a painting, and the
-- plain look, get a quiet panel with a compass.
local function picture(parent)
  local p = CreateFrame("Frame", nil, parent)
  local edge = p:CreateTexture(nil, "BACKGROUND")
  edge:SetAllPoints()
  edge:SetColorTexture(HSQ.Skin:Role("edge"))
  p.tex = p:CreateTexture(nil, "ARTWORK")
  p.tex:SetPoint("TOPLEFT", 1, -1)
  p.tex:SetPoint("BOTTOMRIGHT", -1, 1)
  p.blank = p:CreateTexture(nil, "ARTWORK", nil, 1)
  p.blank:SetPoint("CENTER", 0, 0)
  p.blank:SetTexture(icon("compass", "INV_Misc_Map_01"))
  p.band = p:CreateTexture(nil, "ARTWORK", nil, 2)
  p.band:SetPoint("BOTTOMLEFT", 1, 1)
  p.band:SetPoint("BOTTOMRIGHT", -1, 1)
  p.band:SetHeight(18)
  p.band:SetColorTexture(HSQ.Skin:Role("shade", 0.62))
  -- light text on the dark band (not the page's ink font)
  p.tag = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  p.tag:SetPoint("CENTER", p.band, "CENTER", 0, 0)
  function p:Set(town, w, h, tag)
    local path, bottom
    if Towns.PlateTexture then path, bottom = Towns.PlateTexture(town.key) end
    if path then
      bottom = bottom or 1
      local aspect = (w and h and h > 0) and (w / h) or 1.5
      HSQ.Skin:Paint(self.tex, path)
      if aspect >= 1.5 then
        -- wider than the plate: keep the full width, trim top and bottom evenly
        local keep = bottom * 1.5 / aspect
        local v = (bottom - keep) / 2
        self.tex:SetTexCoord(0, 1, v, v + keep)
      else
        local keep = aspect / 1.5
        local u = (1 - keep) / 2
        self.tex:SetTexCoord(u, u + keep, 0, bottom)
      end
      self.blank:Hide()
    else
      self.tex:SetTexCoord(0, 1, 0, 1)
      self.tex:SetColorTexture(HSQ.Skin:Role("zebra", 0.25))
      local s = math.max(16, math.min(48, math.floor((h or 48) * 0.5)))
      self.blank:SetSize(s, s)
      self.blank:Show()
    end
    self.band:SetShown(tag ~= nil)
    self.tag:SetText(tag or "")
  end
  return p
end

-- The gold frame of a chosen tab, drawn round a cell (hidden until shown).
local function goldFrame(parent)
  local g = CreateFrame("Frame", nil, parent)
  g:SetAllPoints()
  local base = g:GetFrameLevel()
  if type(base) == "number" then g:SetFrameLevel(base + 3) end
  local function edge(p1, p2, w, h)
    local t = g:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(HSQ.Skin:Role("thumb", 1))
    t:SetPoint(p1, g, p1, 0, 0)
    t:SetPoint(p2, g, p2, 0, 0)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
  end
  edge("TOPLEFT", "TOPRIGHT", nil, 2)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 2)
  edge("TOPLEFT", "BOTTOMLEFT", 2, nil)
  edge("TOPRIGHT", "BOTTOMRIGHT", 2, nil)
  g:Hide()
  return g
end

-- When the guild's current town was picked (nil when not known: the default
-- town, or a town a guild family shares).
local function chosenAt(town)
  if not town then return nil end
  if HSQ.Families and HSQ.Families.SharedTown and HSQ.Families:SharedTown() then return nil end
  local list = HSQ.Ledger:Entries("towncfg")
  local e = list[#list]
  if e and e.d and e.d.town == town.key and type(e.t) == "number" then return e.t end
  return nil
end

local function townTab(f)
  local pickedKey, picked       -- the town in the preview (the guild's own until another is clicked)
  local towns, town, chosen = {}, nil, false
  local rowStep = 100           -- pixels one row of towns takes (set by layout)

  local gallery = W.Card(f, L["Towns"])
  HSQ.Help:Anchor("townhall.town.list", gallery)
  local scroll = quietScroll(gallery.body)
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  snapWheel(scroll, function() return rowStep end)

  local cells = {}
  local function cell(i)
    local b = cells[i]
    if b then return b end
    b = CreateFrame("Button", nil, scroll.child)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    b.sel:SetColorTexture(HSQ.Skin:Role("wash", 0.18))
    b.sel:Hide()
    b.gold = goldFrame(b)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("wash"))
    b.pic = picture(b)
    b.pic:SetPoint("TOPLEFT", 4, -4)
    b.name = W.Text(b, "", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.pic, "BOTTOMLEFT", 0, -5)
    b.name:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.name:SetWordWrap(false)
    b.kind = W.Text(b, "", "GameFontDisableSmall")
    b.kind:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
    b.kind:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.kind:SetWordWrap(false)
    b.mood = wrapped(b)
    b.mood:SetPoint("TOPLEFT", b.kind, "BOTTOMLEFT", 0, -3)
    b.mood:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 3)
    b:SetScript("OnClick", function(self)
      if self.town then pickedKey = self.town.key; f:Refresh() end
    end)
    cells[i] = b
    return b
  end

  -- the picked town, larger
  local preview = W.Card(f, " ")
  HSQ.Help:Anchor("townhall.town.preview", preview)
  preview.title:SetPoint("RIGHT", preview, "RIGHT", -14, 0)
  preview.title:SetWordWrap(false)
  local pb = preview.body
  local big = picture(pb)
  big:SetPoint("TOPLEFT", 0, 0)
  local kind = W.Text(pb, "", "GameFontNormalSmall")
  kind:SetPoint("TOPLEFT", big, "BOTTOMLEFT", 0, -8)
  local mood = wrapped(pb, "GameFontHighlight")
  mood:SetPoint("TOPLEFT", kind, "BOTTOMLEFT", 0, -4)
  mood:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  local facts = scrollText(pb, "GameFontHighlightSmall")
  facts:SetPoint("TOPLEFT", mood, "BOTTOMLEFT", 0, -8)
  facts:SetPoint("BOTTOMRIGHT", pb, "BOTTOMRIGHT", -BAR, 64)
  local current = wrapped(pb, "GameFontDisableSmall")
  current:SetPoint("BOTTOMLEFT", 0, 32)
  current:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  current:SetJustifyV("BOTTOM")
  local set = W.Button(pb, L["Make this our town"], 170, function()
    local t = picked
    if not t then HSQ:Print(L["Pick a town first."]) return end
    W.Confirm("HSQ_SETTOWN", string.format(L["Move the guild's home to %s?"], t.name), function()
      local ok, why = HSQ.Town:SetTown(t.key)
      if not ok then HSQ:Print(tostring(why)) end
    end)
  end, "crimson")
  set:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("townhall.town.set", set)
  -- one line above the button: what choosing a town does
  local shares = wrapped(pb, "GameFontDisableSmall")
  shares:SetPoint("BOTTOMLEFT", 0, 32)
  shares:SetPoint("RIGHT", pb, "RIGHT", 0, 0)
  shares:SetWordWrap(false)
  shares:SetText(L["Everyone's Town Square will show this town."])
  shares:Hide()
  -- the town already is ours: say so instead of showing a button that can do nothing
  local isOurs = W.Text(pb, L["This is our town"], "GameFontNormal")
  isOurs:SetPoint("BOTTOMLEFT", 0, 4)
  isOurs:Hide()

  local function ours(t) return town and t.key == town.key and L["Our town"] or nil end

  local function layout()
    local w, h = size(f)
    if not w then return end
    local leftW = math.floor((w - GAP) * 0.58)
    local rightW = w - leftW - GAP
    place(gallery, f, 0, 0, leftW, h)
    place(preview, f, leftW + GAP, 0, rightW, h)

    -- the gallery: at least two columns, more as the window grows
    local sw = leftW - 24 - BAR
    local cols = math.max(2, math.floor((sw + 8) / 188))
    local tw = math.max(40, math.floor((sw - 8 * (cols - 1)) / cols))
    local ph = math.floor((tw - 8) * 0.56)
    local th = ph + 76
    -- whole rows only: rows are made a little taller so the last visible one is not cut
    local rows = math.ceil(#towns / cols)
    local _, rowH, scrolls = Logic.WholeRows(h - 46, th, 8, rows)
    if scrolls then
      th = rowH
      ph = th - 76
    end
    rowStep = th + 8
    for i, t in ipairs(towns) do
      local b = cell(i)
      place(b, scroll.child, ((i - 1) % cols) * (tw + 8), math.floor((i - 1) / cols) * (th + 8), tw, th)
      b.pic:SetSize(tw - 8, ph)
      b.pic:Set(t, tw - 8, ph, ours(t))
    end
    scroll.child:SetHeight(math.max(10, rows * (th + 8) - 8))

    -- the preview: the picture takes up to a third of the card
    local pw, bodyH = math.max(40, rightW - 24), h - 46
    local bh = math.max(40, math.min(math.floor(pw / 1.5), math.floor(bodyH * 0.36)))
    big:SetSize(pw, bh)
    if picked then big:Set(picked, pw, bh, ours(picked)) end
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    town, chosen = HSQ.Town:Current()
    towns = Towns.Allowed(HSQ.Town:Faction())
    picked = nil
    for _, t in ipairs(towns) do if t.key == pickedKey then picked = t end end
    picked = picked or town
    pickedKey = picked.key
    local can = HSQ.Permissions:Can("town.build") and true or false
    layout()

    for i, t in ipairs(towns) do
      local b = cell(i)
      b.town = t
      b.name:SetText(t.name)
      b.kind:SetText(townKind(t))
      b.mood:SetText(t.mood and L[t.mood] or "")
      b.sel:SetShown(t.key == pickedKey)
      b.gold:SetShown(t.key == pickedKey)
      b:Show()
    end
    for i = #towns + 1, #cells do cells[i]:Hide() end

    preview:SetTitle(picked.name)
    kind:SetText(townKind(picked))
    mood:SetText(picked.mood and L[picked.mood] or "")
    local isOursNow = picked.key == town.key
    local sections = {}
    for _, s in ipairs(HSQ.MainWindow:VisibleSections()) do
      if Towns.SECTION_FUNCTION[s.id] and s.id ~= "settings" then sections[#sections + 1] = { id = s.id, label = L[s.label] } end
    end
    local lines = {}
    for _, fact in ipairs(Logic.TownFacts(picked, {
      members = HSQ.Members.byName, plates = Towns.PLATES, sections = sections, chosenAt = isOursNow and chosenAt(town) or nil,
    })) do
      lines[#lines + 1] = Theme:PageHex("heading") .. fact.head .. "|r\n" .. fact.text
    end
    facts:SetBody(table.concat(lines, "\n\n"))

    -- the bottom of the card: a button for the Guild Master, or the plain fact
    local showText = isOursNow and (chosen or not can)
    local showBtn = can and not showText
    local showCurrent = not (isOursNow and chosen)
    current:SetShown(showCurrent)
    if showCurrent then
      current:SetText(L["Our town: "] .. town.name .. (chosen and "" or (" " .. L["(default until the Guild Master picks one)"])))
    end
    local slot = (showBtn or showText) and 32 or 0
    shares:SetShown(showBtn)
    if showBtn then slot = slot + 16 end
    current:SetPoint("BOTTOMLEFT", pb, "BOTTOMLEFT", 0, slot)
    facts:SetPoint("BOTTOMRIGHT", pb, "BOTTOMRIGHT", -BAR, slot + (showCurrent and 34 or 0))
    set:SetShown(showBtn)
    isOurs:SetShown(showText)
  end
end

---------------------------------------------------------------------------
-- The section
---------------------------------------------------------------------------
local TABS = { { key = "news", label = "News" }, { key = "week", label = "This week" }, { key = "info", label = "Guild info" },
  { key = "timeline", label = "Timeline" }, { key = "log", label = "Guild log" }, { key = "ranks", label = "Ranks" }, { key = "town", label = "Town" } }
-- the week in review lives in UI/WeekReviewTab.lua
local function weekTab(f) if HSQ.WeekReviewTab then HSQ.WeekReviewTab.Build(f) end end
local BUILDERS = { news = newsTab, week = weekTab, info = infoTab, timeline = timelineTab, log = logTab, ranks = ranksTab, town = townTab }
-- Other files may add tabs through HSQ.TownHallTabs. The guild family is a card
-- on the Guild info tab now, and the town list is built here, so registrations
-- for those two keys are not shown as tabs of their own.
local MERGED = { family = true }

MainWindow:RegisterSection({
  id = "townhall", order = 40, icon = "Interface\\Icons\\INV_Misc_Note_02",
  label = "Town Hall", line = "News, guild info, timeline, guild log and ranks",
  build = function(body)
    local tabs, builders = {}, {}
    for _, t in ipairs(TABS) do tabs[#tabs + 1] = t; builders[t.key] = BUILDERS[t.key] end
    for _, t in ipairs(HSQ.TownHallTabs or {}) do
      if not builders[t.key] and not MERGED[t.key] then
        tabs[#tabs + 1] = { key = t.key, label = t.label }
        builders[t.key] = t.build
      end
    end
    W.TabbedSection(body, tabs, builders, { "LEDGER_CHANGED", "GUILD_INFO_UPDATED", "RIGHTS_CHANGED",
      "FAMILY_EVENTS", "FAMILY_POINTS", "FAMILY_TOWN" })
  end,
  onShow = function(body) body.Refresh() end,
})
