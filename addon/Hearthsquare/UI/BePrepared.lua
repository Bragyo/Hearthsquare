-- War Room tab "Be Prepared": my list, bosses, shopping and the guild list editor.
--
-- The tab is a shell with its own row of sub-tabs. Other files add theirs with
--   HSQ.BePrepared:RegisterTab({ key = "records", label = "Records", order = 50,
--     visible = function() return true end,
--     build = function(frame) ... frame.Refresh = function() ... end end })
-- at load time. A sub-tab is built the first time it is opened; one whose
-- `visible` says no has no button, and the row is laid out again whenever
-- that changes. Orders used here: 10, 20, 30, 40.
local _, HSQ = ...
local BePrepared = HSQ:NewModule("BePrepared")
local W, L, Util, Supplies = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Supplies

local GAP, TILE_H = 10, 52
local PICK_H = 40 -- a row of dropdowns with their labels above
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"
local GREY = { 0.55, 0.55, 0.55 } -- fixed color: grey for a row that is off or not needed, as in the game
local WHITE = { 1, 1, 1 } -- common items: the page's normal ink (the skin turns white into ink)

---------------------------------------------------------------------------
-- The shell
---------------------------------------------------------------------------
local registered = {} -- key -> def
local shell

-- Add a sub-tab (or replace the one with the same key). See the top of this file.
function BePrepared:RegisterTab(def)
  if type(def) ~= "table" or type(def.key) ~= "string" or type(def.build) ~= "function" then return false end
  def.order = tonumber(def.order) or 100
  registered[def.key] = def
  if shell and shell.opened then shell:Refresh() end
  return true
end

local function visibleTabs()
  local out = {}
  for _, def in pairs(registered) do
    local show = true
    if def.visible ~= nil then
      local ok, v = pcall(def.visible)
      show = ok and v and true or false
    end
    if show then out[#out + 1] = def end
  end
  table.sort(out, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    return a.key < b.key
  end)
  return out
end

-- The sub-tabs that show right now, in order: { keys }.
function BePrepared:Tabs()
  local keys = {}
  for i, def in ipairs(visibleTabs()) do keys[i] = def.key end
  return keys
end

local function tabButton(bar, def)
  local words = L[def.label or def.key]
  local b = W.Button(bar, words, 90, function() shell:Select(def.key) end, "stone")
  local fs = b.GetFontString and b:GetFontString()
  local textW = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(textW) ~= "number" or textW <= 0 then textW = Util.Chars(words) * 7 end
  b.tabWidth = math.max(80, math.floor(textW + 26))
  if W.Hall() then W.Hall():SubTab(b, def.label or def.key, textW) end
  b:SetWidth(b.tabWidth)
  b.key = def.key
  return b
end

-- The War Room calls this once with the tab's frame. Nothing is built until
-- the tab is opened for the first time.
function BePrepared:Build(frame)
  if shell then return shell end
  shell = { frame = frame, buttons = {}, pages = {}, built = {}, opened = false }
  self.shell = shell
  local bar = CreateFrame("Frame", nil, frame)
  bar:SetHeight(24)
  bar:SetPoint("TOPLEFT", 0, 0)
  bar:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  bar.buttons = {} -- the buttons that show, in order (the same shape as W.Tabs)
  function bar:Select(key) shell:Select(key) end
  shell.bar = bar

  -- A strip under the sub-tabs: the three level words on the tabs that use
  -- them, or who a tab is for (def.audience). Height 0 when it has nothing.
  local strip = CreateFrame("Frame", nil, frame)
  strip:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, 0)
  strip:SetPoint("RIGHT", frame, "RIGHT", 0, 0)
  strip:SetHeight(1)
  strip.text = W.Text(strip, "", "GameFontDisableSmall")
  strip.text:SetPoint("TOPLEFT", strip, "TOPLEFT", 2, -5)
  strip.text:SetPoint("RIGHT", strip, "RIGHT", -214, 0)
  -- My role, on every sub-tab: the lists, the shopping and the enchant advice
  -- all follow it, so it is changed in one place that is always in sight.
  local roleDrop = W.Dropdown(strip, 130, { { value = "melee", label = "Melee" } }, function(v)
    Supplies:SetMyRole(v)
    shell:Refresh()
  end)
  roleDrop:SetPoint("TOPRIGHT", strip, "TOPRIGHT", 0, -3)
  local roleLabel = W.Text(strip, L["My role"], "GameFontNormal")
  roleLabel:SetPoint("RIGHT", roleDrop, "LEFT", -8, 0)
  W.AttachHelp(roleDrop, L["My role"], L["The role you raid in. Your list, your shopping and the enchant advice follow it. Change it here at any time."])
  HSQ.Help:Anchor("prep.role", roleDrop)
  shell.role = roleDrop
  function shell:SyncRole()
    local roles = {}
    for _, role in ipairs(HSQ.SupplyData.RolesOf(Supplies.MyClass())) do
      roles[#roles + 1] = { value = role, label = Supplies.ROLE_LABEL[role] }
    end
    local any = #roles > 0
    if any then
      roleDrop:SetOptions(roles)
      roleDrop:SetValue(Supplies:MyRole())
    end
    roleDrop:SetShown(any)
    roleLabel:SetShown(any)
    return any
  end
  strip.text:SetWordWrap(true)
  strip.text:SetJustifyH("LEFT")
  strip.text:SetJustifyV("TOP")
  shell.strip = strip
  function shell:SetStrip(def)
    local words, height = "", 1
    if def and def.legend then
      words = L["Required: the raid insists on it."] .. "  " .. L["Recommended: worth bringing."] .. "  " .. L["Optional: nice to have."]
      height = 32
      -- a member who may not edit the guild's lists reads who can (the tab for it is hidden from them)
      if not Supplies:CanEdit() then
        words = words .. "\n" .. L["The guild's requirements are set on the tab \"Guild list\" by ranks with the right \"Manage raid supplies\" and by Consumable Managers."]
        height = 58
      end
    elseif def and def.audience then
      words = L["For Consumable Managers"]
      height = 20
    end
    -- (the role box needs its room on every sub-tab, words or none)
    if shell:SyncRole() then height = math.max(height, 30) end
    strip.text:SetText(words)
    strip:SetHeight(height)
    strip:SetShown(height > 1)
    strip.words = words
  end

  -- Lay the row out again when the set of visible sub-tabs changed.
  function shell:Sync()
    local list = visibleTabs()
    local keys = {}
    for i, def in ipairs(list) do keys[i] = def.key end
    local stamp = table.concat(keys, "\1")
    if stamp ~= self.stamp then
      self.stamp = stamp
      for _, b in pairs(self.buttons) do b:Hide() end
      for i = #bar.buttons, 1, -1 do bar.buttons[i] = nil end
      for i, def in ipairs(list) do
        local b = self.buttons[def.key]
        if not b then
          b = tabButton(bar, def)
          self.buttons[def.key] = b
        end
        b:Show()
        bar.buttons[i] = b
      end
      self.placedAt = nil
    end
    self:Place()
    local found = false
    for _, key in ipairs(keys) do if key == self.current then found = true end end
    if not found then self.current = keys[1] end
    return keys
  end

  -- Put the buttons in rows: an officer or manager has eight sub-tabs, more
  -- than one row holds at the smallest window. The pages hang under the bar,
  -- so they move down with it.
  function shell:Place()
    local width = frame:GetWidth()
    if type(width) ~= "number" or width < 100 then width = 612 end
    width = math.floor(width)
    if self.placedAt == width then return end
    self.placedAt = width
    if W.Hall() then W.Hall():FitSubTabs(bar.buttons, width) end
    local x, row = 0, 0
    for _, b in ipairs(bar.buttons) do
      if x > 0 and x + b.tabWidth > width then x, row = 0, row + 1 end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", bar, "TOPLEFT", x, -row * 28)
      x = x + b.tabWidth + 4
    end
    bar.rows = row + 1
    bar:SetHeight(24 + row * 28)
  end
  frame:HookScript("OnSizeChanged", function() if shell.opened then shell:Place() end end)

  function shell:Select(key)
    local def = registered[key]
    local showing = false
    for _, b in ipairs(bar.buttons) do if b.key == key then showing = true end end
    if not (def and showing) then return false end
    self.current, bar.selected = key, key
    for _, b in ipairs(bar.buttons) do
      if HSQ.Skin and HSQ.Skin:Enabled() then
        b:SetStyle(b.key == key and "gold" or "stone")
      elseif b.key == key then b:LockHighlight() else b:UnlockHighlight() end
    end
    local page = self.pages[key]
    if not page then
      page = CreateFrame("Frame", nil, frame)
      page:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, -8)
      page:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", 0, 0)
      self.pages[key] = page
    end
    if not self.built[key] then
      self.built[key] = true
      HSQ.SafeCall(def.build, page)
    end
    for k, p in pairs(self.pages) do p:SetShown(k == key) end
    self:SetStrip(def)
    local refresh = page.Refresh
    if type(refresh) == "function" then HSQ.SafeCall(refresh, page) end
    return true
  end

  function shell:Refresh()
    self.opened = true
    self:Sync()
    if self.current then self:Select(self.current) end
  end

  frame.Refresh = function() shell:Refresh() end
  -- the War Room refreshes its visible tab on guild records and the roster;
  -- these are the other things the sub-tabs depend on (each registered once)
  for _, ev in ipairs({ "SUPPLIES_CHANGED", "RIGHTS_CHANGED", "PROFESSIONS_UPDATED", "ATLAS_NAMES" }) do
    HSQ:On(ev, function()
      if shell.opened and frame:IsVisible() then shell:Refresh() end
    end)
  end
  return shell
end

-- Open the War Room on Be Prepared, at one of its sub-tabs.
function BePrepared:Open(key)
  local MainWindow = HSQ.MainWindow
  if not (MainWindow and MainWindow.Open) then return false end
  MainWindow:Open("warroom")
  local page = MainWindow.pages and MainWindow.pages.warroom
  local tabs = page and page.body and page.body.tabs
  if tabs and tabs.Select then tabs:Select("prepared") end
  if shell and key then shell:Select(key) end
  return true
end

---------------------------------------------------------------------------
-- Small helpers shared by the sub-tabs
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or fallback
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
local function fill(list, parent, bottom, top)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(top or 0))
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

-- Long "nothing here" notes wrap inside their list instead of running past the card.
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

local function qualityColor(id)
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.NameOf) then return nil end
  local _, quality = Atlas.NameOf(id, true)
  local c = quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
  return nil
end

-- The item's link when the game has it (for chat and the order form), else its name.
local function linkOrName(id)
  local d = HSQ.Items and HSQ.Items.Describe and HSQ.Items.Describe(id)
  if d and type(d.link) == "string" and not Util.IsSecret(d.link) then return d.link end
  return Supplies.ItemName(id)
end

local function levelText(level)
  return L[Supplies.LEVEL_LABEL[level] or "Optional"]
end

local function layerText(r)
  if r.layer == "mine" then return r.from and L["Changed by you"] or L["Your own"] end
  return L[Supplies.LAYER_LABEL[r.layer] or "Guild list"]
end

-- "Potion, Required, Guild list" for the picked line.
local function aboutLine(r)
  local words = Supplies.KIND_LABEL[r.kind or ""] or Supplies.KIND_LABEL.other
  local kind = L[words]
  return table.concat({ kind, levelText(r.level), layerText(r) }, DOT)
end

local LEVEL_OPTIONS = {
  { value = "required", label = "Required" },
  { value = "recommended", label = "Recommended" },
  { value = "optional", label = "Optional" },
}

-- A row for one line of a list. opts: counts (show what I carry), boss (name the
-- boss first), picked (the row is the picked one), off (a line that was taken off).
local function lineRow(r, opts)
  local parts = {}
  if opts.boss then parts[#parts + 1] = opts.boss end
  if opts.off then
    parts[#parts + 1] = opts.off
  else
    parts[#parts + 1] = levelText(r.level)
    -- the standard list is the usual case and says nothing; the guild's and your own lines say so
    if r.locked then parts[#parts + 1] = L["Locked by the guild"]
    elseif r.layer ~= "addon" then parts[#parts + 1] = layerText(r) end
    if r.bosses and not opts.boss then parts[#parts + 1] = table.concat(r.bosses, ", ") end
    if opts.counts and r.inBank then parts[#parts + 1] = string.format(L["%d in your bank"], r.bank) end
    if opts.supply then parts[#parts + 1] = "|cff66dd66+ " .. L["The guild supplies this"] .. "|r" end -- fixed color: green mark for a supplied item
  end
  local right = string.format("x%d", r.count)
  if opts.off then
    right = ""
  elseif opts.counts then
    right = string.format(L["%d of %d in bags"], r.have or 0, r.count)
  end
  local words = table.concat(parts, DOT)
  local row = { row = r, id = r.id, icon = Supplies.ItemIcon(r.id), link = "item:" .. r.id, right = right,
    color = (opts.off or (opts.counts and r.ok)) and GREY or qualityColor(r.id) or WHITE, selected = opts.picked and true or false, onClick = opts.onClick,
    menu = opts.menu }
  row.title = Supplies.ItemName(r.id)
  row.line = words
  if opts.supply then
    row.tipExtra = string.format(L["The guild supplies this: %s"],
      HSQ.Util.Plural(opts.supply.count, L["1 per raid night"], L["%d per raid night"]))
  end
  return row
end

-- The form beside a list: an item, a count and a level.
local function lineForm(parent)
  local form = {}
  local itemBox = W.LinkBox(parent, 200)
  itemBox:SetPoint("TOPLEFT", 0, -16)
  itemBox:SetPoint("RIGHT", parent, "RIGHT", 0, 0)
  if itemBox.SetMaxBytes then itemBox:SetMaxBytes(200) end
  W.Label(parent, L["Item (link or number)"], itemBox)
  W.AttachHelp(itemBox, L["Item (link or number)"], L["Shift-click an item into this box, paste its link, or type its item number."])
  local countBox = W.EditBox(parent, 54)
  countBox:SetNumeric(true)
  countBox:SetMaxLetters(4)
  countBox:SetPoint("TOPLEFT", itemBox, "BOTTOMLEFT", 0, -24)
  W.Label(parent, L["Count"], countBox)
  local level = W.Dropdown(parent, 140, LEVEL_OPTIONS, function() end)
  level:SetPoint("LEFT", countBox, "RIGHT", 8, 0)
  W.Label(parent, L["Level"], level)
  W.AttachHelp(level, L["Level"], L["Required lines are what the raid insists on. Recommended and Optional lines are advice."])
  itemBox:SetScript("OnTabPressed", function() countBox:SetFocus() end)
  countBox:SetScript("OnTabPressed", function() itemBox:SetFocus() end)
  form.itemBox, form.countBox, form.level = itemBox, countBox, level

  -- item number, count and level as typed (the item is nil when it can't be read)
  function form:Read()
    local id = Supplies.ReadItem(itemBox:GetText())
    local count = math.floor(tonumber(countBox:GetText() or "") or 0)
    if count < 1 then count = 1 end
    return id, math.min(count, Supplies.MAX_COUNT), level.value or "recommended"
  end
  function form:Fill(r)
    local link = linkOrName(r.id)
    itemBox:SetText(link ~= Supplies.ItemName(r.id) and link or tostring(r.id))
    countBox:SetText(tostring(r.count or 1))
    level:SetValue(r.level or "recommended")
  end
  function form:Clear()
    itemBox:SetText("")
    countBox:SetText("")
    level:SetValue("recommended")
  end
  level:SetValue("recommended")
  return form
end

local NO_ITEM = function() return L["Type an item number, or shift-click an item into the box."] end

-- The right-click menu of a line of my own list: change how many I want, take
-- it off, or (a line I took off) put it back. say(text) and refresh() are the page's.
local function mineMenu(r, isOff, say, refresh)
  local id = r.id
  if isOff then
    return { { label = L["Put back"], onPick = function()
      local ok, why = Supplies:ResetMine(r.offScope or Supplies:MyScope(), id)
      say(ok and L["Back on your list."] or why)
      refresh()
    end } }
  end
  local menu = { { label = L["Change count"], onPick = function()
    W.AskCount(string.format(L["How many %s do you want?"], Supplies.ItemName(id)), r.count, function(n)
      local ok, why = Supplies:SetMine(Supplies:MyScope(), id, n, r.level)
      say(ok and L["Saved on your own list."] or why)
      refresh()
    end, Supplies.MAX_COUNT)
  end } }
  if not r.locked then
    menu[#menu + 1] = { label = L["Take off my list"], onPick = function()
      local ok, why = Supplies:RemoveMine(Supplies:MyScope(), id)
      say(ok and L["Taken off your list."] or why)
      refresh()
    end }
  end
  return menu
end

-- The button under a list that opens the window to pick consumables from.
local function browseButton(parent, open)
  local b = W.Button(parent, L["Browse consumables"], 180, open, "crimson")
  b:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 0, 2)
  W.AttachHelp(b, L["Browse consumables"], L["Opens a list of consumables by kind, with a search box. Click an item to add it. Click as many as you like."])
  return b
end

-- Open Artisan's Row's order form with this text filled in.
local function openOrder(text)
  local Artisans = HSQ.Artisans
  if Artisans and type(Artisans.Order) == "function" then return Artisans.Order(text) end
  local MainWindow = HSQ.MainWindow
  if not (MainWindow and MainWindow.Open) then return end
  MainWindow:Open("artisans")
  local page = MainWindow.pages and MainWindow.pages.artisans
  local body = page and page.body
  if body and body.tabs and body.tabs.Select then body.tabs:Select("orders") end
  -- the form's first box is where "what do you need crafted" goes
  local orders = body and type(body.frames) == "table" and body.frames.orders
  local function firstBox(f, depth)
    if type(f) ~= "table" or type(f.GetChildren) ~= "function" or depth > 4 then return nil end
    for _, child in ipairs({ f:GetChildren() }) do
      if type(child) == "table" and type(child.GetObjectType) == "function" then
        if child:GetObjectType() == "EditBox" then
          if not (child.IsNumeric and child:IsNumeric() == true) then return child end
        else
          local hit = firstBox(child, depth + 1)
          if hit then return hit end
        end
      end
    end
    return nil
  end
  local ok, box = pcall(firstBox, orders, 0)
  if ok and type(box) == "table" and type(box.SetText) == "function" then
    box:SetText(text)
    if box.SetFocus then box:SetFocus() end
  else
    HSQ:Print(string.format(L["Order to post: %s"], text))
  end
end

---------------------------------------------------------------------------
-- My list
---------------------------------------------------------------------------
local function mineTab(f)
  local tiles = {
    W.StatTile(f, "check", L["Required items"]),
    W.StatTile(f, "chest", L["Still in your bank"]),
    W.StatTile(f, "star", L["Recommended missing"]),
  }
  HSQ.Help:Anchor("prep.mine.tiles", tiles[1], tiles[#tiles])
  -- (the role is chosen in the "My role" box of the strip, on every sub-tab)
  local listCard = W.Card(f, L["My list"])
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 104
  list.emptyText = L["There is no list for your class yet."]
  fill(list, listCard.body, 36)
  local browse = browseButton(listCard.body, function()
    HSQ.SupplyPicker:Open({
      title = L["Add to my list"],
      list = function()
        local on = {}
        for _, r in ipairs((Supplies:MyList())) do on[r.id] = true end
        return on
      end,
      add = function(id, count) return Supplies:SetMine(Supplies:MyScope(), id, count, "recommended") end,
    })
  end)
  HSQ.Help:Anchor("prep.mine.browse", browse)
  f.browse = browse

  HSQ.Help:Anchor("prep.mine.list", listCard)
  local formCard = W.Card(f, L["Add or change a line"])
  HSQ.Help:Anchor("prep.mine.form", formCard)
  local fb = formCard.body
  local about = wrapped(fb)
  about:SetPoint("TOPLEFT", 0, 0)
  about:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  if about.SetMaxLines then about:SetMaxLines(2) end
  local holder = CreateFrame("Frame", nil, fb)
  holder:SetPoint("TOPLEFT", 0, -34)
  holder:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  holder:SetHeight(86)
  local form = lineForm(holder)
  local note = wrapped(fb, "GameFontDisableSmall")
  local picked -- the picked item

  local function find(id)
    local rows, hidden = Supplies:MyList()
    for _, r in ipairs(rows) do if r.id == id then return r, false end end
    for _, r in ipairs(hidden) do if r.id == id then return r, true end end
    return nil
  end
  local function say(text) note:SetText(text or "") end

  local save = W.Button(fb, L["Save line"], 96, function()
    local id, count, level = form:Read()
    if not id then say(NO_ITEM()) return end
    local scope = Supplies:MyScope()
    local ok, why = Supplies:SetMine(scope, id, count, level)
    if not ok then say(why) return end
    picked = id
    say(L["Saved on your own list."])
    f:Refresh()
  end, "crimson")
  save:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -8)
  W.AttachHelp(save, L["Save line"], L["Adds the item to your own list, or changes its count and level for you."])
  HSQ.Help:Anchor("prep.mine.save", save)
  local off = W.Button(fb, L["Take off"], 90, function()
    if not picked then say(L["Pick a line first."]) return end
    local r, isOff = find(picked)
    if not r then return end
    local ok, why
    if isOff then
      ok, why = Supplies:ResetMine(r.offScope or Supplies:MyScope(), picked)
    else
      ok, why = Supplies:RemoveMine(Supplies:MyScope(), picked)
    end
    if not ok then say(why) return end
    say(isOff and L["Back on your list."] or L["Taken off your list."])
    f:Refresh()
  end, "stone")
  off:SetPoint("LEFT", save, "RIGHT", 8, 0)
  W.AttachHelp(off, L["Take off"], L["Takes the picked line off your list. Lines the guild requires stay."])
  note:SetPoint("TOPLEFT", save, "BOTTOMLEFT", 0, -8)
  note:SetPoint("RIGHT", fb, "RIGHT", 0, 0)

  local function pick(row)
    picked = row.id
    local r = find(picked)
    if r then form:Fill(r) end
    say("")
    f:Refresh()
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.58)
    place(listCard, f, 0, top, leftW, rest)
    place(formCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local rows, hidden = Supplies:MyList()
    local data = {}
    local supplied = {}
    if HSQ.Quartermaster and HSQ.Quartermaster.LinesOf then
      local ok, lines = pcall(HSQ.Quartermaster.LinesOf, HSQ.Quartermaster)
      if ok and type(lines) == "table" then
        for _, l in ipairs(lines) do supplied[l.id] = l end
      end
    end
    local missing, inBank, recommended, required = 0, 0, 0, 0
    for _, r in ipairs(rows) do
      if r.level == "required" then
        required = required + 1
        if not r.ok then missing = missing + 1 end
      elseif r.level == "recommended" and not r.ok then
        recommended = recommended + 1
      end
      if r.inBank then inBank = inBank + 1 end
      data[#data + 1] = lineRow(r, { counts = true, picked = picked == r.id, onClick = pick, supply = supplied[r.id],
        menu = mineMenu(r, false, say, function() f:Refresh() end) })
    end
    for _, r in ipairs(hidden) do
      data[#data + 1] = lineRow(r, { off = L["Taken off by you"], picked = picked == r.id, onClick = pick,
        menu = mineMenu(r, true, say, function() f:Refresh() end) })
    end
    f.list = list
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    if missing == 0 then
      tiles[1]:Set(required > 0 and L["Ready"] or L["None yet"], L["Required items"])
    else
      tiles[1]:Set(missing, L["Required missing"])
    end
    tiles[2]:Set(inBank)
    tiles[3]:Set(recommended)

    local r, isOff = nil, false
    if picked then r, isOff = find(picked) end
    if picked and not r then picked = nil end
    off:SetText(isOff and L["Put back"] or L["Take off"])
    if not r then
      about:SetText(L["Pick a line to change it for yourself, or add an item of your own."])
    elseif isOff then
      about:SetText(L["You took this line off your list."])
    elseif r.locked then
      about:SetText(L["Locked by the guild. You can raise the count."])
    else
      about:SetText(aboutLine(r))
    end
  end
end

---------------------------------------------------------------------------
-- Bosses
---------------------------------------------------------------------------
local TONIGHT, EVERY = "\1tonight", "\1all"

-- The places for a dropdown, with the next raid first: options, and the place
-- behind the "next raid" entry.
local function placeOptions(withNone)
  local options = {}
  local Q = HSQ.Quartermaster
  local tonight, ev, running
  if Q and Q.Tonight then
    local where, _, event, _, on = Q:Tonight()
    tonight, ev, running = where, event, on
  else
    local where, _, event = Supplies:Tonight()
    tonight, ev = where, event
  end
  if tonight then
    local shown = ev and ev.title or tonight
    local words = running and string.format(L["Raid now: %s"], shown) or string.format(L["Next raid: %s"], shown)
    options[#options + 1] = { value = TONIGHT, label = words }
  end
  if withNone then options[#options + 1] = { value = EVERY, label = "My list only" } end
  for _, p in ipairs(Supplies:Places()) do
    local words = p.label
    options[#options + 1] = { value = p.name, label = words }
  end
  return options, tonight
end

local function bossesTab(f)
  local selPlace, selBoss = nil, EVERY
  local picked -- { id, boss }
  local mode = "mine" -- which layer the form writes: "mine" or "guild"
  local placeDrop = W.Dropdown(f, 200, { { value = EVERY, label = "No dungeon or raid known" } }, function(v)
    selPlace, selBoss, picked = v, EVERY, nil
    f:Refresh()
  end)
  local intro = wrapped(f, "GameFontDisableSmall")
  intro:SetText(L["What to bring for each boss. Pick a dungeon or raid, then a boss."])
  W.Label(f, L["Dungeon or raid"], placeDrop)
  HSQ.Help:Anchor("prep.bosses.raid", placeDrop)
  local bossDrop = W.Dropdown(f, 200, { { value = EVERY, label = "Every boss" } }, function(v)
    selBoss, picked = v, nil
    f:Refresh()
  end)
  W.Label(f, L["Boss"], bossDrop)
  HSQ.Help:Anchor("prep.bosses.boss", bossDrop)
  -- officers and Consumable Managers choose which layer they are writing
  local modeDrop = W.Dropdown(f, 170, { { value = "mine", label = "My own list" }, { value = "guild", label = "The guild's preset" } }, function(v)
    mode, picked = v, nil
    f:Refresh()
  end)
  W.Label(f, L["Whose list"], modeDrop)
  HSQ.Help:Anchor("prep.bosses.mode", modeDrop)
  W.AttachHelp(modeDrop, L["Whose list"], L["Your own list is yours alone. The guild's preset is for every raider, and its Required lines are locked."])

  local listCard = W.Card(f, L["For every boss"])
  HSQ.Help:Anchor("prep.bosses.list", listCard)
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 104
  fill(list, listCard.body, 12)

  local formCard = W.Card(f, L["Add or change a line"])
  HSQ.Help:Anchor("prep.bosses.form", formCard)
  local fb = formCard.body
  local about = wrapped(fb)
  about:SetPoint("TOPLEFT", 0, 0)
  about:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  if about.SetMaxLines then about:SetMaxLines(2) end
  local holder = CreateFrame("Frame", nil, fb)
  holder:SetPoint("TOPLEFT", 0, -34)
  holder:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  holder:SetHeight(86)
  local form = lineForm(holder)
  local note = wrapped(fb, "GameFontDisableSmall")
  local function say(text) note:SetText(text or "") end

  local thePlace -- the Atlas name behind the dropdown's choice
  local function bossOf()
    if selBoss ~= EVERY then return selBoss end
    return picked and picked.boss or nil
  end
  local function scopeOf(boss)
    if not (thePlace and boss) then return nil end
    return Supplies.BossScope(thePlace, boss)
  end
  -- the lines of one boss as the chosen layer sees them: rows, and the rows taken off
  local function linesOf(boss)
    if mode == "guild" then
      local rows, off = {}, {}
      for _, r in ipairs(Supplies:GuildLines(scopeOf(boss))) do
        r.boss = boss
        if r.off then off[#off + 1] = r else rows[#rows + 1] = r end
      end
      return rows, off
    end
    return Supplies:BossList(thePlace, boss)
  end
  local function find(id, boss)
    if not (thePlace and boss) then return nil end
    local rows, off = linesOf(boss)
    for _, r in ipairs(rows) do if r.id == id then return r, false end end
    for _, r in ipairs(off) do if r.id == id then return r, true end end
    return nil
  end
  local function needScope()
    local scope = scopeOf(bossOf())
    if not scope then say(L["Pick a boss first."]) end
    return scope
  end

  local save = W.Button(fb, L["Save line"], 96, function()
    local scope = needScope()
    if not scope then return end
    local id, count, level = form:Read()
    if not id then say(NO_ITEM()) return end
    local ok, why
    if mode == "guild" then ok, why = Supplies:SetGuildLine(scope, id, count, level)
    else ok, why = Supplies:SetMine(scope, id, count, level) end
    if not ok then say(why) return end
    picked = { id = id, boss = bossOf() }
    say(mode == "guild" and L["Saved on the guild's list."] or L["Saved on your own list."])
    f:Refresh()
  end, "crimson")
  save:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -8)
  W.AttachHelp(save, L["Save line"], L["Adds the item for this boss, or changes its count and level."])
  local off = W.Button(fb, L["Take off"], 90, function()
    local scope = needScope()
    if not scope then return end
    if not picked then say(L["Pick a line first."]) return end
    local id = picked.id
    local _, isOff = find(id, picked.boss)
    if mode ~= "guild" then
      local ok, why
      if isOff then ok, why = Supplies:ResetMine(scope, id) else ok, why = Supplies:RemoveMine(scope, id) end
      if not ok then say(why) return end
      say(isOff and L["Back on your list."] or L["Taken off your list."])
      f:Refresh()
    elseif isOff then
      local ok, why = Supplies:ResetGuildLine(scope, id)
      say(ok and L["Back on the guild's list."] or why)
      f:Refresh()
    else
      W.Confirm("HSQ_SUPPLY_REMOVE", string.format(L["Take %s off the guild's list for this boss?"], Supplies.ItemName(id)), function()
        local ok, why = Supplies:RemoveGuildLine(scope, id)
        say(ok and L["Taken off the guild's list."] or why)
        f:Refresh()
      end)
    end
  end, "stone")
  off:SetPoint("LEFT", save, "RIGHT", 8, 0)
  W.AttachHelp(off, L["Take off"], L["Takes the picked line off. Lines the guild requires stay on your own list."])
  note:SetPoint("TOPLEFT", save, "BOTTOMLEFT", 0, -8)
  note:SetPoint("RIGHT", fb, "RIGHT", 0, 0)

  local function pick(row)
    picked = { id = row.id, boss = row.row.boss }
    form:Fill(row.row)
    say("")
    f:Refresh()
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    intro:ClearAllPoints()
    intro:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    intro:SetWidth(w)
    placeDrop:ClearAllPoints()
    placeDrop:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -34)
    bossDrop:ClearAllPoints()
    bossDrop:SetPoint("LEFT", placeDrop, "RIGHT", GAP, 0)
    modeDrop:ClearAllPoints()
    modeDrop:SetPoint("LEFT", bossDrop, "RIGHT", GAP, 0)
    local top = PICK_H + 18 + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.58)
    place(listCard, f, 0, top, leftW, rest)
    place(formCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local can = Supplies:CanEdit() and true or false
    if not can then mode = "mine" end
    modeDrop:SetShown(can)
    if modeDrop.label then modeDrop.label:SetShown(can) end
    modeDrop:SetValue(mode)

    local options, tonight = placeOptions(false)
    if #options == 0 then options = { { value = EVERY, label = "No dungeon or raid known" } } end
    local known = false
    for _, o in ipairs(options) do if o.value == selPlace then known = true end end
    if not known then selPlace, selBoss, picked = options[1].value, EVERY, nil end
    placeDrop:SetOptions(options)
    placeDrop:SetValue(selPlace)
    thePlace = (selPlace == TONIGHT and tonight) or (selPlace ~= EVERY and selPlace) or nil

    local bosses = thePlace and Supplies:Bosses(thePlace) or {}
    local bossOptions = { { value = EVERY, label = "Every boss" } }
    local labels, bossKnown = {}, selBoss == EVERY
    for _, b in ipairs(bosses) do
      local words = b.label
      bossOptions[#bossOptions + 1] = { value = b.name, label = words }
      labels[b.name] = b.label
      if b.name == selBoss then bossKnown = true end
    end
    if not bossKnown then selBoss, picked = EVERY, nil end
    bossDrop:SetOptions(bossOptions)
    bossDrop:SetValue(selBoss)

    local data = {}
    local offWords = mode == "guild" and L["Taken off by the guild"] or L["Taken off by you"]
    local function addBoss(boss, named)
      local rows, hidden = linesOf(boss)
      local shown = named and (labels[boss] or boss) or nil
      for _, r in ipairs(rows) do
        data[#data + 1] = lineRow(r, { counts = mode ~= "guild", boss = shown,
          picked = picked ~= nil and picked.id == r.id and picked.boss == boss, onClick = pick })
      end
      for _, r in ipairs(hidden) do
        data[#data + 1] = lineRow(r, { off = offWords, boss = shown,
          picked = picked ~= nil and picked.id == r.id and picked.boss == boss, onClick = pick })
      end
    end
    if thePlace and selBoss == EVERY then
      for _, b in ipairs(bosses) do addBoss(b.name, true) end
    elseif thePlace then
      addBoss(selBoss, false)
    end
    if not thePlace then
      list.emptyText = L["The Loot Atlas knows no raid with bosses yet. They appear here once it does."]
    elseif selBoss == EVERY then
      list.emptyText = L["No boss of this raid has a preset yet."]
    else
      list.emptyText = L["Nothing special is needed for this boss yet."]
    end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    listCard:SetTitle(selBoss == EVERY and L["For every boss"] or string.format(L["For %s"], labels[selBoss] or selBoss))

    local r, isOff
    if picked then r, isOff = find(picked.id, picked.boss) end
    if picked and not r then picked = nil end
    off:SetText(isOff and L["Put back"] or L["Take off"])
    if mode == "guild" then
      about:SetText(L["Editing the guild's preset. Required lines are locked for all."])
    elseif not r then
      about:SetText(L["Three layers: Hearthsquare's, the guild's and your own."])
    elseif isOff then
      about:SetText(L["You took this line off your list."])
    elseif r.locked then
      about:SetText(L["Locked by the guild. You can raise the count."])
    else
      about:SetText(aboutLine(r))
    end
  end
end

---------------------------------------------------------------------------
-- Shopping
---------------------------------------------------------------------------
local ALL_MATS = -1 -- the "everything together" row

-- "Dreamfoil 12/30, Crystal Vial 0/1": what is needed and how many I have.
local function matsText(mats)
  local parts = {}
  for _, m in ipairs(mats) do
    parts[#parts + 1] = string.format("%s %d/%d", Supplies.ItemName(m.item), math.min(m.have or 0, m.need), m.need)
  end
  return table.concat(parts, ", ")
end

local function shoppingTab(f)
  local selPlace
  local picked
  local placeDrop = W.Dropdown(f, 240, { { value = EVERY, label = "My list only" } }, function(v)
    selPlace, picked = v, nil
    f:Refresh()
  end)
  W.Label(f, L["Shopping for"], placeDrop)
  HSQ.Help:Anchor("prep.shop.raid", placeDrop)
  -- the list as a small window that stays up while shopping (UI/ShoppingWindow.lua)
  local toWindow = W.Button(f, L["Open as a window"], 150, function()
    local Window, Shopping = HSQ.ShoppingWindow, HSQ.Shopping
    if Window and Shopping then Window:Open(Shopping.RAID) end
  end, "stone")
  W.WidenToWords(toWindow)
  W.AttachHelp(toWindow, L["Open as a window"], L["Opens your shopping list as a small window that stays on screen while you shop. Its list \"For the raid\" is what you still miss for the next raid. It ticks what you have, and at a vendor it has Buy buttons."])
  HSQ.Help:Anchor("prep.shop.window", toWindow)
  f.toWindow = toWindow

  local listCard = W.Card(f, L["Still to get"])
  HSQ.Help:Anchor("prep.shop.list", listCard)
  -- the list is mine to change: this leads to where items are added
  local toMine = W.Button(listCard, L["Change my list"], 130, function() shell:Select("mine") end, "stone")
  toMine:SetPoint("TOPRIGHT", listCard, "TOPRIGHT", -12, -7)
  W.AttachHelp(toMine, L["Change my list"], L["Opens the tab My list, where you add items of your own and change counts and levels."])
  local list = W.RichList(listCard.body, W.Hall() and 48 or 44)
  list.rightWidth = 44
  list.wrapLines = true -- "Everything together" and long material lines take two lines
  list.emptyText = L["Nothing to buy or craft: you have everything on this list."]
  fill(list, listCard.body, 12)

  local detailCard = W.Card(f, L["Details"])
  HSQ.Help:Anchor("prep.shop.detail", detailCard)
  local db = detailCard.body
  local what = wrapped(db)
  what:SetPoint("TOPLEFT", 0, 0)
  what:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  local makers = W.RichList(db, 28)
  makers.rightWidth = 60
  makers.emptyText = L["No guildmate is known to craft this."]
  local current -- the picked shopping row
  local order = W.Button(db, L["Post an order"], 118, function()
    if not (current and current.id ~= ALL_MATS) then return end
    openOrder(string.format("%d x %s", current.need, linkOrName(current.id)))
  end, "crimson")
  order:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("prep.shop.order", order)
  W.AttachHelp(order, L["Post an order"], L["Opens the order form with this filled in, for any crafter to take."])
  -- the picked line on my own list: how many I want, or take it off
  local wantBox = W.EditBox(db, 54)
  wantBox:SetNumeric(true)
  wantBox:SetMaxLetters(4)
  wantBox:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 34)
  W.Label(db, L["How many you want"], wantBox)
  W.AttachHelp(wantBox, L["How many you want"], L["How many of this item you want to have, for a raid night or for your week. It is saved on your own list."])
  local wantFor -- the item the box was filled for (typing is not written over by a redraw)
  local wantNote = wrapped(db, "GameFontDisableSmall")
  wantNote:SetPoint("LEFT", order, "RIGHT", 8, 0)
  wantNote:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  if wantNote.SetMaxLines then wantNote:SetMaxLines(2) end
  local saveWant = W.Button(db, L["Save count"], 96, function()
    if not (current and current.id ~= ALL_MATS) then return end
    local count = math.floor(tonumber(wantBox:GetText() or "") or 0)
    if count < 1 then wantNote:SetText(L["Type how many you want, or take the line off."]) return end
    local ok, why = Supplies:SetMine(Supplies:MyScope(), current.id, math.min(count, Supplies.MAX_COUNT), current.level)
    wantFor = nil
    wantNote:SetText(ok and L["Saved on your own list."] or (why or ""))
    f:Refresh()
  end, "crimson")
  saveWant:SetPoint("LEFT", wantBox, "RIGHT", 6, 0)
  local offWant = W.Button(db, L["Take off"], 90, function()
    if not (current and current.id ~= ALL_MATS) then return end
    local ok, why = Supplies:RemoveMine(Supplies:MyScope(), current.id)
    wantFor = nil
    wantNote:SetText(ok and L["Taken off your list."] or (why or ""))
    f:Refresh()
  end, "stone")
  offWant:SetPoint("LEFT", saveWant, "RIGHT", 6, 0)
  W.AttachHelp(offWant, L["Take off"], L["Takes the picked line off your list. Lines the guild requires stay."])
  HSQ.Help:Anchor("prep.shop.want", wantBox, offWant)
  f.want = { box = wantBox, save = saveWant, off = offWant, note = wantNote, toMine = toMine }

  local function layout()
    local w, h = size(f)
    if not w then return end
    placeDrop:ClearAllPoints()
    placeDrop:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -16)
    toWindow:ClearAllPoints()
    toWindow:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -16)
    local top = PICK_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.54)
    place(listCard, f, 0, top, leftW, rest)
    place(detailCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    what:SetWidth(math.max(40, w - leftW - GAP - 24))
    makers:ClearAllPoints()
    makers:SetPoint("TOPLEFT", db, "TOPLEFT", 0, -math.max(60, math.floor((rest - 46) * 0.42)))
    makers:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, f.want.shown and 80 or 34)
    fitEmpty(list, leftW - 24)
    fitEmpty(makers, w - leftW - GAP - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  local function pick(row)
    picked = row.id
    wantNote:SetText("")
    f:Refresh()
  end

  function f:Refresh()
    local options, tonight = placeOptions(true)
    local known = false
    for _, o in ipairs(options) do if o.value == selPlace then known = true end end
    if not known then selPlace, picked = options[1].value, nil end
    placeDrop:SetOptions(options)
    placeDrop:SetValue(selPlace)
    local thePlace = (selPlace == TONIGHT and tonight) or (selPlace ~= EVERY and selPlace) or nil

    local rows = Supplies:Shopping(thePlace)
    local total, unknown = Supplies:ShoppingMaterials(rows)
    local wanted = {} -- my own list's lines by item, for the right-click menu
    if thePlace == nil then
      for _, r in ipairs((Supplies:MyList())) do wanted[r.id] = r end
    end
    local data = {}
    current = nil
    -- the Details card never waits for a click: the first line is picked by itself
    if picked == nil then picked = (#total > 0 and ALL_MATS) or (rows[1] and rows[1].id) or nil end
    if #total > 0 then
      local words = matsText(total)
      local row = { id = ALL_MATS, icon = icon("crate", ICONS .. "INV_Crate_01"), right = "", selected = picked == ALL_MATS, onClick = pick,
        tooltip = { title = L["Everything together"], body = words } }
      row.title = L["Everything together"]
      row.line = words
      data[#data + 1] = row
      if picked == ALL_MATS then current = { id = ALL_MATS, mats = total, unknown = unknown } end
    end
    for _, s in ipairs(rows) do
      local words
      if s.mats then words = matsText(s.mats)
      elseif s.vendor then words = L["Sold by vendors"]
      else words = L["Bought from a vendor or dropped"] end
      local row = { id = s.id, icon = Supplies.ItemIcon(s.id), link = "item:" .. s.id, color = qualityColor(s.id),
        right = string.format("x%d", s.need), selected = picked == s.id, onClick = pick }
      -- my own list alone: a right-click changes the line (a raid's list is made of several)
      if thePlace == nil and wanted[s.id] then
        row.menu = mineMenu(wanted[s.id], false, function(text) wantNote:SetText(text or "") end, function() wantFor = nil; f:Refresh() end)
      end
      row.title = Supplies.ItemName(s.id)
      row.line = levelText(s.level) .. DOT .. words
      data[#data + 1] = row
      if picked == s.id then current = s end
    end
    if picked and not current then picked = nil end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())

    local crafters = {}
    if not current then
      what:SetText(L["Pick a line to see what it takes and who can craft it."])
    elseif current.id == ALL_MATS then
      local text = L["Materials for everything you can craft from this list:"] .. "\n" .. matsText(current.mats)
      if current.unknown > 0 then
        text = text .. "\n" .. Util.Plural(current.unknown, L["1 item has no known materials."], L["%d items have no known materials."])
      end
      what:SetText(text)
    else
      local lines = { string.format("%d x %s", current.need, Supplies.ItemName(current.id)) }
      if current.mats then
        lines[#lines + 1] = L["Materials:"] .. " " .. matsText(current.mats)
      elseif current.vendor then
        lines[#lines + 1] = L["Sold by vendors"]
      else
        lines[#lines + 1] = L["Bought from a vendor or dropped"]
      end
      what:SetText(table.concat(lines, "\n"))
      for i, name in ipairs(current.crafters) do
        local m = HSQ.Members:Get(name)
        local class = m and m.class
        local row = { member = name, right = i <= current.online and L["Online"] or "",
          setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end }
        row.title = name
        row.line = ""
        crafters[#crafters + 1] = row
      end
    end
    makers:SetData(crafters)
    local canOrder = current ~= nil and current.id ~= ALL_MATS and not current.vendor
    order:SetShown(canOrder and true or false)
    makers:SetShown(current ~= nil and current.id ~= ALL_MATS)
    -- my own list can be changed from here; a raid's list is made of several
    -- (the bosses' presets too), so that one is changed on its own tabs
    local mine = thePlace == nil and current ~= nil and current.id ~= ALL_MATS
    f.want.shown = mine and true or false
    for _, x in ipairs({ wantBox, saveWant, offWant }) do x:SetShown(mine) end
    if wantBox.label then wantBox.label:SetShown(mine) end
    if mine and wantFor ~= current.id then
      wantFor = current.id
      wantBox:SetText(tostring(current.count or current.need or 1))
    elseif not mine then
      wantFor = nil
    end
    layout()
  end
end

---------------------------------------------------------------------------
-- Guild list (the editor, for those who may edit)
---------------------------------------------------------------------------
local function className(class)
  local names = _G.LOCALIZED_CLASS_NAMES_MALE
  local name = type(names) == "table" and names[class]
  if type(name) == "string" and name ~= "" then return name end
  return class:sub(1, 1) .. class:sub(2):lower()
end

local function guildTab(f)
  local Data = HSQ.SupplyData
  local selClass, selRole = EVERY, nil
  local picked
  local showManagers = false

  local classOptions = { { value = EVERY, label = "Everyone" } }
  for _, class in ipairs(Data.CLASSES) do
    local words = className(class)
    classOptions[#classOptions + 1] = { value = class, label = words }
  end
  local classDrop = W.Dropdown(f, 150, classOptions, function(v)
    selClass, selRole, picked = v, nil, nil
    f:Refresh()
  end)
  W.Label(f, L["List for"], classDrop)
  HSQ.Help:Anchor("prep.guild.class", classDrop)
  local roleDrop = W.Dropdown(f, 130, { { value = "melee", label = "Melee" } }, function(v)
    selRole, picked = v, nil
    f:Refresh()
  end)
  W.Label(f, L["Role"], roleDrop)
  local swapView = W.Button(f, L["Consumable Managers"], 176, function()
    showManagers = not showManagers
    f:Refresh()
  end, "stone")
  HSQ.Help:Anchor("prep.guild.managers", swapView)
  W.AttachHelp(swapView, L["Consumable Managers"], L["Members named here may edit the guild's lists and boss presets, whatever their rank."])

  local listCard = W.Card(f, L["Guild list"])
  HSQ.Help:Anchor("prep.guild.list", listCard)
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 50
  list.emptyText = L["This list is empty. Add its first line on the right."]
  fill(list, listCard.body, 36)

  -- the line form
  local formCard = W.Card(f, L["Add or change a line"])
  HSQ.Help:Anchor("prep.guild.form", formCard)
  local fb = formCard.body
  local holder = CreateFrame("Frame", nil, fb)
  holder:SetPoint("TOPLEFT", 0, 0)
  holder:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  holder:SetHeight(86)
  local form = lineForm(holder)
  local note = wrapped(fb, "GameFontDisableSmall")
  local function say(text) note:SetText(text or "") end

  local function scopeNow()
    if selClass == EVERY then return Supplies.ALL end
    return Supplies.ClassScope(selClass, selRole)
  end
  local function find(id)
    for _, r in ipairs(Supplies:GuildLines(scopeNow())) do if r.id == id then return r end end
    return nil
  end

  local save = W.Button(fb, L["Save line"], 96, function()
    local id, count, level = form:Read()
    if not id then say(NO_ITEM()) return end
    local ok, why = Supplies:SetGuildLine(scopeNow(), id, count, level)
    if not ok then say(why) return end
    picked = id
    say(L["Saved on the guild's list."])
    f:Refresh()
  end, "crimson")
  save:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -8)
  W.AttachHelp(save, L["Save line"], L["Adds the line to the guild's list, or changes its count and level. A Required line is locked for every raider."])
  local remove = W.Button(fb, L["Remove"], 80, function()
    if not picked then say(L["Pick a line first."]) return end
    local r = find(picked)
    if not r then return end
    local scope, id = scopeNow(), picked
    if r.off then
      local ok, why = Supplies:ResetGuildLine(scope, id)
      say(ok and L["Back on the guild's list."] or why)
      f:Refresh()
      return
    end
    W.Confirm("HSQ_SUPPLY_REMOVE", string.format(L["Take %s off the guild's list?"], Supplies.ItemName(id)), function()
      local ok, why = Supplies:RemoveGuildLine(scope, id)
      say(ok and L["Taken off the guild's list."] or why)
      f:Refresh()
    end)
  end, "stone")
  remove:SetPoint("LEFT", save, "RIGHT", 8, 0)
  W.AttachHelp(remove, L["Remove"], L["Takes the picked line off the guild's list."])
  local swap = W.Button(fb, L["Swap for another item"], 180, function()
    if not picked then say(L["Pick the line to replace first."]) return end
    local id = form:Read()
    if not id then say(NO_ITEM()) return end
    if id == picked then say(L["Put the new item in the box, then swap."]) return end
    local ok, why = Supplies:SwapGuildLine(scopeNow(), picked, id)
    if not ok then say(why) return end
    picked = id
    say(L["Swapped."])
    f:Refresh()
  end, "quiet")
  swap:SetPoint("TOPLEFT", save, "BOTTOMLEFT", 0, -6)
  W.AttachHelp(swap, L["Swap for another item"], L["Replaces the picked line with the item in the box, keeping its count and level."])
  note:SetPoint("TOPLEFT", swap, "BOTTOMLEFT", 0, -8)
  note:SetPoint("RIGHT", fb, "RIGHT", 0, 0)

  -- the managers
  local mgrCard = W.Card(f, L["Consumable Managers"])
  local mb = mgrCard.body
  local managers = W.RichList(mb, 30)
  managers.rightWidth = 1
  managers.emptyText = L["Nobody is named yet."]
  local nameBox = W.EditBox(mb, 130)
  nameBox:SetMaxLetters(40) -- a full name: first name, a space, surname
  W.Label(mb, L["Guild member"], nameBox)
  local mgrNote = wrapped(mb, "GameFontDisableSmall")
  local pickedManager
  local function sayManager(text) mgrNote:SetText(text or "") end
  local nameBtn = W.Button(mb, L["Name"], 70, function()
    local name = Util.Trim(nameBox:GetText() or "")
    local ok, why = Supplies:SetManager(name, true)
    if not ok then sayManager(why) return end
    nameBox:SetText("")
    sayManager(string.format(L["%s is a Consumable Manager now."], HSQ.Members:Resolve(name) or name))
    f:Refresh()
  end, "crimson")
  W.AttachHelp(nameBtn, L["Name"], L["Names this guild member a Consumable Manager."])
  local unnameBtn = W.Button(mb, L["Un-name"], 80, function()
    local name = pickedManager
    if not name then sayManager(L["Pick a manager first."]) return end
    W.Confirm("HSQ_SUPPLY_UNNAME", string.format(L["Take the Consumable Manager role from %s?"], name), function()
      local ok, why = Supplies:SetManager(name, false)
      sayManager(ok and string.format(L["%s is no longer a Consumable Manager."], name) or why)
      pickedManager = nil
      f:Refresh()
    end)
  end, "stone")
  W.AttachHelp(unnameBtn, L["Un-name"], L["Takes the role from the picked manager. What they wrote while named stays."])
  nameBox:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 30)
  nameBtn:SetPoint("LEFT", nameBox, "RIGHT", 8, 0)
  unnameBtn:SetPoint("LEFT", nameBtn, "RIGHT", 8, 0)
  mgrNote:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 0)
  mgrNote:SetPoint("RIGHT", mb, "RIGHT", 0, 0)
  mgrNote:SetHeight(26)
  managers:SetPoint("TOPLEFT", mb, "TOPLEFT", 0, 0)
  managers:SetPoint("BOTTOMRIGHT", mb, "BOTTOMRIGHT", 0, 78)

  local function pick(row)
    picked = row.id
    form:Fill(row.row)
    say("")
    f:Refresh()
  end

  local browse = browseButton(listCard.body, function()
    HSQ.SupplyPicker:Open({
      title = L["Add to the guild's list"],
      list = function()
        local on = {}
        for _, r in ipairs(Supplies:GuildLines(scopeNow())) do if not r.off then on[r.id] = true end end
        return on
      end,
      add = function(id, count) return Supplies:SetGuildLine(scopeNow(), id, count, "recommended") end,
    })
  end)
  f.browse, f.list = browse, list

  -- the right-click menu of a line of the guild's list
  local function guildMenu(r)
    local scope, id = scopeNow(), r.id
    if r.off then
      return { { label = L["Put back"], onPick = function()
        local ok, why = Supplies:ResetGuildLine(scope, id)
        say(ok and L["Back on the guild's list."] or why)
        f:Refresh()
      end } }
    end
    return {
      { label = L["Change count"], onPick = function()
        W.AskCount(string.format(L["How many %s does the guild ask for?"], Supplies.ItemName(id)), r.count, function(n)
          local ok, why = Supplies:SetGuildLine(scope, id, n, r.level)
          say(ok and L["Saved on the guild's list."] or why)
          f:Refresh()
        end, Supplies.MAX_COUNT)
      end },
      { label = L["Take off the guild's list"], onPick = function()
        W.Confirm("HSQ_SUPPLY_REMOVE", string.format(L["Take %s off the guild's list?"], Supplies.ItemName(id)), function()
          local ok, why = Supplies:RemoveGuildLine(scope, id)
          say(ok and L["Taken off the guild's list."] or why)
          f:Refresh()
        end)
      end },
    }
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    classDrop:ClearAllPoints()
    classDrop:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -16)
    roleDrop:ClearAllPoints()
    roleDrop:SetPoint("LEFT", classDrop, "RIGHT", GAP, 0)
    swapView:ClearAllPoints()
    swapView:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -16)
    local top = PICK_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.56)
    place(listCard, f, 0, top, leftW, rest)
    place(formCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    place(mgrCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    fitEmpty(list, leftW - 24)
    fitEmpty(managers, w - leftW - GAP - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    classDrop:SetValue(selClass)
    local roles = {}
    if selClass ~= EVERY then
      local fits = false
      for _, role in ipairs(Data.RolesOf(selClass)) do
        local words = Supplies.ROLE_LABEL[role]
        roles[#roles + 1] = { value = role, label = words }
        if role == selRole then fits = true end
      end
      if not fits then selRole = roles[1].value end
      roleDrop:SetOptions(roles)
      roleDrop:SetValue(selRole)
    end
    roleDrop:SetShown(selClass ~= EVERY)
    if roleDrop.label then roleDrop.label:SetShown(selClass ~= EVERY) end

    local data = {}
    for _, r in ipairs(Supplies:GuildLines(scopeNow())) do
      data[#data + 1] = lineRow(r, { off = r.off and L["Taken off by the guild"] or nil, picked = picked == r.id, onClick = pick,
        menu = guildMenu(r) })
    end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    if selClass == EVERY then
      listCard:SetTitle(L["For every raider"])
    else
      listCard:SetTitle(string.format("%s%s%s", className(selClass), DOT, L[Supplies.ROLE_LABEL[selRole] or "Melee"]))
    end

    local r = picked and find(picked) or nil
    if picked and not r then picked = nil end
    remove:SetText(r and r.off and L["Put back"] or L["Remove"])

    local canName = Supplies:CanName()
    formCard:SetShown(not showManagers)
    mgrCard:SetShown(showManagers)
    swapView:SetText(showManagers and L["Edit the lists"] or L["Consumable Managers"])
    local rows = {}
    for _, name in ipairs(Supplies:Managers()) do
      local m = HSQ.Members:Get(name)
      local class = m and m.class
      local row = { member = name, selected = pickedManager == name,
        setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end,
        onClick = function() pickedManager = name; f:Refresh() end }
      row.title = name
      row.line = m and m.rankName or ""
      rows[#rows + 1] = row
    end
    managers:SetData(rows)
    nameBox:SetShown(canName)
    if nameBox.label then nameBox.label:SetShown(canName) end
    nameBtn:SetShown(canName)
    unnameBtn:SetShown(canName)
    if not canName then sayManager(L["Only those with the right to manage raid supplies can name managers."]) end
  end
end

---------------------------------------------------------------------------
BePrepared:RegisterTab({ key = "mine", label = "My list", order = 10, build = mineTab, legend = true })
BePrepared:RegisterTab({ key = "bosses", label = "Bosses", order = 20, build = bossesTab, legend = true })
BePrepared:RegisterTab({ key = "shopping", label = "Shopping", order = 30, build = shoppingTab })
BePrepared:RegisterTab({ key = "guild", label = "Guild list", order = 40, build = guildTab, legend = true,
  visible = function() return Supplies:CanEdit() end })
