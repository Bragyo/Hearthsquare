-- Artisan's Row: who can craft what (professions, their crafters and each
-- crafter's recipes), crafting orders, upgrades a guildmate can craft for you,
-- shared cooldowns, the guild's recipe book (who knows which recipe and who still
-- needs it), and your own professions with your full recipe list.
-- Every tab is built from the shared page parts: stat tiles on top, cards with
-- rich rows below, and a layout() that runs again whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Theme, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Theme, HSQ.Util
local Professions, Contracts, Items = HSQ.Professions, HSQ.Contracts, HSQ.Items

local GAP, TILE_H = 10, 52
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local DAY = 86400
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

-- A list inside a card: leaves room below for the "N more (scroll)" note and for
-- a row of buttons (bottom = how much to leave; top = room for a box above).
local function fill(list, parent, bottom, top)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(top or 0))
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

local function qualityColor(quality)
  local c = quality and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
end

-- Color a text like a rich row's title: readable on parchment.
local function tint(fs, parent, c)
  local r, g, b
  if c then
    r, g, b = c[1], c[2], c[3]
    if HSQ.Skin then r, g, b = HSQ.Skin:QualityColor(parent, r, g, b) end
  elseif HSQ.Skin then
    r, g, b = HSQ.Skin:Color(parent, "accent")
  else
    r, g, b = Theme:Color("accent")
  end
  fs:SetTextColor(r, g, b)
end

-- Tab moves through a form's boxes in order.
local function tabOrder(...)
  local boxes = { ... }
  for i, box in ipairs(boxes) do
    local nextBox = boxes[i % #boxes + 1]
    box:SetScript("OnTabPressed", function() nextBox:SetFocus() end)
  end
end

-- A scrolling area whose scroll bar only shows while there is something to scroll.
local function quietScroll(parent)
  local scroll = W.Scroll(parent)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  return scroll
end

-- "Label: value" with the label in the page's heading color.
local function fact(label, value)
  return Theme:PageHex("heading") .. label .. ":|r " .. tostring(value)
end

-- Buttons along the bottom of a card: only the ones that apply are shown, left to right.
-- Each entry is { button, width, shown }.
local function lineUp(parent, buttons)
  local x = 0
  for _, b in ipairs(buttons) do
    b[1]:SetShown(b[3] and true or false)
    if b[3] then
      b[1]:ClearAllPoints()
      b[1]:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 0)
      x = x + b[2] + 6
    end
  end
end

-- People ------------------------------------------------------------------
local function isOnline(name)
  local m = name and HSQ.Members:Get(name)
  return m and m.online and true or false
end

local function onlineWord(name) return isOnline(name) and L["Online"] or L["Offline"] end

local function classOf(name)
  local m = name and HSQ.Members:Get(name)
  return m and m.class
end

local function whisper(name)
  if name and name ~= HSQ.Members.me then Util.Whisper(name) end
end

-- What a crafting order for one crafter's recipe says.
local function orderText(recipe, crafter) return recipe .. " (" .. crafter .. ")" end

-- Pictures ----------------------------------------------------------------
-- Profession pictures by their English names; other languages get the hammer.
local PROF_ICONS = {
  Alchemy = "Trade_Alchemy", Blacksmithing = "Trade_BlackSmithing", Enchanting = "Trade_Engraving", Engineering = "Trade_Engineering",
  Leatherworking = "Trade_LeatherWorking", Tailoring = "Trade_Tailoring", Mining = "Trade_Mining", Herbalism = "Trade_Herbalism",
  Skinning = "INV_Misc_Pelt_Wolf_01", Cooking = "INV_Misc_Food_15", Fishing = "Trade_Fishing", ["First Aid"] = "Spell_Holy_SealOfSacrifice",
  Jewelcrafting = "INV_Misc_Gem_01", Inscription = "INV_Inscription_Tradeskill01",
}
local function profIcon(prof)
  local known = prof and PROF_ICONS[prof]
  local paint = known and W.Thing((prof:lower():gsub("%s", "")))
  if paint then return paint end
  if known then return ICONS .. known end
  return icon("hammer", "Trade_BlackSmithing")
end

-- The game's stand-in picture (a gold W) is no picture: many recipes carry it.
local function noPicture(tex)
  if tex == nil or tex == 0 or tex == "" or tex == Professions.NO_PICTURE then return true end
  return type(tex) == "string" and tex:lower():match("[\\/]temp$") ~= nil
end

-- A recipe's picture: the item it makes (what the crafter shared, else what
-- the game says it makes), else the recipe's own picture from the game, else
-- its profession's. Never the game's stand-in.
local function recipeIcon(id, item, prof)
  item = item or Professions:MadeItem(id)
  if item then
    local d = Items.Describe(item)
    if not noPicture(d.icon) then return d.icon end
  end
  local n, T, S = tonumber(id), _G.C_TradeSkillUI, _G.C_Spell
  if n and T and T.GetRecipeOutputItemData then
    local ok, out = pcall(T.GetRecipeOutputItemData, n)
    if ok and type(out) == "table" and not noPicture(out.icon) then return out.icon end
  end
  if n and S and S.GetSpellTexture then
    local ok, tex = pcall(S.GetSpellTexture, n)
    if ok and not noPicture(tex) then return tex end
  end
  return profIcon(prof)
end
Professions.RecipeIcon = recipeIcon -- other pages and the tests ask here

-- For rich rows: the picture is only looked up for rows that are on screen.
local function lazyIcon(id, item, prof)
  return function(tex)
    tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    tex:SetTexture(recipeIcon(id, item, prof))
  end
end

-- Every shared recipe by its name in lower case: { id, item, prof }. Used to
-- find a picture for a crafting order, which is free text.
local function recipeIndex()
  local index = {}
  for name, person in pairs(Professions:People()) do
    if Professions:Listed(name) then
      for prof, p in pairs(person.profs) do
        for _, id in ipairs(Professions.RecipesIn(p)) do
          local key = Professions:RecipeName(id):lower()
          local e = index[key]
          if not e then
            e = { id = id, prof = prof }
            index[key] = e
          end
          if not e.item and type(p.o) == "table" then e.item = p.o[id] or p.o[tostring(id)] end
        end
      end
    end
  end
  return index
end

-- Cooldowns ---------------------------------------------------------------
-- "Ready now" or "in 3h 12m"; the second value says whether it is ready.
local function readyText(ready, now)
  local left = (tonumber(ready) or 0) - now
  if left <= 0 then return L["Ready now"], true end
  return string.format(L["in %dh %dm"], math.floor(left / 3600), math.floor(left % 3600 / 60)), false
end

---------------------------------------------------------------------------
-- Page parts built here (the kit has no such part)
---------------------------------------------------------------------------
-- The picked thing at the top of a details card: its picture, a name that may
-- wrap over three lines, and wrapped lines of facts below it.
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
  -- tex: a picture, or a function(texture) that sets one (a class picture)
  function d:Set(tex, name, color, lines, bottom)
    if type(tex) == "function" then
      tex(self.icon)
    else
      self.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      self.icon:SetTexture(tex or QUESTION)
    end
    self.name:SetText(name or "")
    tint(self.name, body, color)
    self.info:SetText(type(lines) == "table" and table.concat(lines, "\n") or (lines or ""))
    self.bottom = bottom or 0
    self:Place()
  end
  d:Place()
  return d
end

-- How old somebody's shared list is: "today", "yesterday", "5 days ago" (nil when unknown).
local function ageText(t, now)
  if type(t) ~= "number" then return nil end
  local days = math.floor(math.max(0, now - t) / DAY)
  if days <= 0 then return L["today"] end
  return Util.Plural(days, L["yesterday"], L["%d days ago"])
end

-- A scrolling list whose rows are laid out here (rich rows can't hold a bar).
-- Rows are made once and reused, and only the ones on screen are drawn.
--   make(row) builds a row's parts; draw(row, entry) fills them.
--   list:SetData(entries): an entry may carry name or title, tip, selected, onClick,
--     and member = a guildmate (pointing at the row then opens their hover card,
--     as the kit's lists do; the plain tooltip shows when hover cards are off).
--   list.emptyText: shown while there is nothing to list.
local function rowList(parent, rowHeight, make, draw)
  local list = CreateFrame("Frame", nil, parent)
  list.rows, list.data, list.offset = {}, {}, 0
  local function count()
    local h = list:GetHeight()
    if type(h) ~= "number" then h = rowHeight end
    return math.max(1, math.floor(h / rowHeight))
  end
  local function newRow(i)
    local r = CreateFrame("Button", nil, list)
    r:SetHeight(rowHeight)
    r:SetPoint("TOPLEFT", 0, -(i - 1) * rowHeight)
    r:SetPoint("RIGHT", list, "RIGHT", 0, 0)
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("rowHover"))
    W.Stripe(r, i)
    r.sel = r:CreateTexture(nil, "BORDER")
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(HSQ.Skin:Role("rowChosen"))
    r.sel:Hide()
    make(r)
    r:SetScript("OnClick", function(b) if b.data and b.data.onClick then b.data.onClick(b.data) end end)
    r:SetScript("OnEnter", function(b)
      local d = b.data
      if not d then return end
      local card = HSQ.HoverCard
      if d.member ~= nil and card and card.Show and card:Show(b, d.member) == true then return end
      GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
      GameTooltip:SetText(d.name or d.title or "", 1, 0.82, 0)
      if d.tip then GameTooltip:AddLine(d.tip, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function()
      GameTooltip:Hide()
      local card = HSQ.HoverCard
      if card and card.Hide then card:Hide() end
    end)
    return r
  end
  function list:Refresh()
    local n = count()
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    for i = 1, n do
      local r = self.rows[i]
      if not r then
        r = newRow(i)
        self.rows[i] = r
      end
      local d = self.data[self.offset + i]
      r.data = d
      if d then
        draw(r, d)
        r.sel:SetShown(d.selected and true or false)
        r:Show()
      else
        r:Hide()
      end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    -- say so when there's more below
    local below = #self.data - self.offset - n
    if below > 0 and not self.more then
      self.more = W.Text(self, "", "GameFontDisableSmall", "RIGHT")
      self.more:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", -6, -12)
    end
    if self.more then self.more:SetText(below > 0 and string.format(L["%d more"], below) or "") end
    -- and when there is nothing at all
    local none = #self.data == 0 and self.emptyText or nil
    if none and not self.empty then
      self.empty = W.Text(self, "", "GameFontDisable", "CENTER")
      self.empty:SetPoint("LEFT", self, "LEFT", 8, 0)
      self.empty:SetPoint("RIGHT", self, "RIGHT", -8, 0)
      self.empty:SetWordWrap(true)
    end
    if self.empty then
      self.empty:SetText(none or "")
      self.empty:SetShown(none ~= nil)
    end
  end
  function list:SetData(rows) self.data = rows or {}; self:Refresh() end
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 2); self:Refresh() end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

-- The professions: picture, name, how many crafters are online and, once the
-- game has listed the profession's recipes here, how much of it the guild knows
-- (a line and a thin bar).
--   list:SetData({ { icon, title, line, cover, known, total, tip, selected, onClick } })
local function professionList(parent)
  local function text(r, font)
    local fs = W.Text(r, "", font)
    fs:SetWordWrap(false)
    return fs
  end
  local function put(fs, r, y)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", r, "TOPLEFT", 42, y)
    fs:SetPoint("RIGHT", r, "RIGHT", -6, 0)
  end
  return rowList(parent, 50, function(r)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(30, 30)
    r.icon:SetPoint("LEFT", 4, 0)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.name = text(r, "GameFontNormal")
    r.line = text(r, "GameFontDisableSmall")
    r.cover = text(r, "GameFontDisableSmall")
    r.meter = W.Meter(r, 60, 4)
    r.meter:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 42, 4)
    r.meter:SetPoint("RIGHT", r, "RIGHT", -8, 0)
  end, function(r, d)
    r.icon:SetTexture(d.icon or QUESTION)
    r.name:SetText(d.title or "")
    tint(r.name, r, nil)
    r.line:SetText(d.line or "")
    -- two lines sit in the middle of the row; with the guild's share there are three and the bar
    local covered = (tonumber(d.total) or 0) > 0
    put(r.name, r, covered and -3 or -10)
    put(r.line, r, covered and -18 or -26)
    put(r.cover, r, -30)
    r.cover:SetText(covered and (d.cover or "") or "")
    r.meter:SetShown(covered)
    if covered then r.meter:Set((tonumber(d.known) or 0) / d.total, "", (tonumber(d.known) or 0) >= d.total) end
  end)
end

-- The crafters of a profession: class picture, name, a dot while they are online
-- (the word Offline otherwise), a skill bar, and below it how many recipes they
-- shared and how old that list is.
--   list:SetData({ { name, class, online, skill, max, line, tip, selected, onClick } })
local ONLINE_DOT = "Interface\\COMMON\\Indicator-Green"
local function crafterList(parent)
  return rowList(parent, 52, function(r)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(34, 34)
    r.icon:SetPoint("LEFT", 4, 0)
    r.dot = r:CreateTexture(nil, "ARTWORK")
    r.dot:SetSize(12, 12)
    r.dot:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -5)
    r.dot:SetTexture(ONLINE_DOT)
    r.side = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.side:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -6)
    r.side:SetWidth(56)
    r.side:SetWordWrap(false)
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 46, -4)
    r.name:SetPoint("RIGHT", r.side, "LEFT", -4, 0)
    r.name:SetWordWrap(false)
    r.meter = W.Meter(r, 60, 14)
    r.meter:SetPoint("TOPLEFT", r, "TOPLEFT", 46, -20)
    r.meter:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.line = W.Text(r, "", "GameFontDisableSmall")
    r.line:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 46, 5)
    r.line:SetPoint("RIGHT", r, "RIGHT", -8, 0)
    r.line:SetWordWrap(false)
  end, function(r, d)
    HSQ.MemberCard.ClassIcon(r.icon, d.class)
    W.RingIcon(r.icon)
    local wood = W.Person(r, d.class, { name = r.name, icon = r.icon, words = { r.line, r.side }, selected = d.selected })
    r.name:SetText(d.name or "")
    local c = d.class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[d.class]
    if not wood then tint(r.name, r, c and { c.r, c.g, c.b } or nil) end
    r.dot:SetShown(d.online and true or false)
    r.side:SetText(d.online and "" or L["Offline"])
    local skill, max = tonumber(d.skill), tonumber(d.max) or 300
    if skill then
      r.meter:Set(max > 0 and skill / max or 0, skill .. " / " .. max, skill >= max)
    else
      r.meter:Set(0, "?")
    end
    r.line:SetText(d.line or "")
  end)
end

---------------------------------------------------------------------------
-- Find a crafter. The search box leads: typing part of an item or recipe name
-- lists the recipes that match with who makes each, and the picked one's
-- crafters with the ways to ask for it. With the box empty: the professions
-- (and how much of each the guild knows), the picked one's crafters and the
-- picked crafter's recipes.
---------------------------------------------------------------------------
local ANSWERS = 40       -- recipes listed for a search; the rest are counted
local NAMES_ASKED = 200  -- made items the game has to fetch a name for, in one refresh
local CRAFTER_FILTERS = { { value = "all", label = "All crafters" }, { value = "online", label = "Online now" },
  { value = "cd", label = "Cooldown ready" } }

-- The names of the items recipes make, in lower case, so the search also finds a
-- recipe by what it makes ("arcanite bar" finds the transmute). Names the game
-- already has are taken at once; the ones it must fetch are asked for a few at a
-- time (they are there by the next refresh), and each item a few times at most.
local madeName, madeAsked = {}, {}
local function learnMadeNames(list)
  local budget = NAMES_ASKED
  for _, e in ipairs(list) do
    local item = e.item
    if item and madeName[item] == nil and (madeAsked[item] or 0) < 4 then
      local name = Items.Describe(item).name
      if type(name) == "string" then
        madeName[item] = name:lower()
      else
        madeAsked[item] = (madeAsked[item] or 0) + 1
        budget = budget - 1
        if budget <= 0 then return end
      end
    end
  end
end

-- "Neo (online), Mira and 2 more": a recipe's crafters, the ones online first.
local function crafterNames(names, cap)
  local shown = {}
  for _, name in ipairs(names) do
    if #shown >= cap then break end
    if isOnline(name) then shown[#shown + 1] = name .. " (" .. L["online"] .. ")" end
  end
  for _, name in ipairs(names) do
    if #shown >= cap then break end
    if not isOnline(name) then shown[#shown + 1] = name end
  end
  local text = table.concat(shown, ", ")
  if #names > #shown then text = string.format(L["%s and %d more"], text, #names - #shown) end
  return text
end

-- What to call the thing a recipe makes when asking for it: its item link when
-- the game knows the item, else the recipe's name.
local function wanted(e)
  local d = e.item and Items.Describe(e.item) or nil
  return d and (d.link or d.name) or e.name
end

-- "Arcanite Bar 4/20, Lava Core 0/2": what a recipe needs and how many of each
-- I carry. Nil while the game says nothing (or hasn't named every material yet).
local function materialsText(id)
  local mats = Professions.Materials and Professions:Materials(id)
  if type(mats) ~= "table" then return nil end
  local C, parts = _G.C_Item, {}
  for _, m in ipairs(mats) do
    local name = Items.Describe(m.item).name
    if type(name) ~= "string" then return nil end
    local have
    if C and C.GetItemCount then
      local ok, n = pcall(C.GetItemCount, m.item)
      if ok and type(n) == "number" and not Util.IsSecret(n) then have = n end
    end
    parts[#parts + 1] = have and (name .. " " .. have .. "/" .. m.need) or (m.need .. " " .. name)
  end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

-- "+ Shopping list" in the head of a card (UI/ShoppingWindow.lua). what(),
-- asked when the click comes, gives the recipe, the item it makes and how
-- many: what the recipe takes goes on my shopping list, and its window opens.
local function shopButton(card, what)
  local b = W.Button(card, L["+ Shopping list"], 120, function()
    local Window = HSQ.ShoppingWindow
    if not Window then return end
    local recipeId, itemId, count = what()
    local ok, why
    if recipeId then ok, why = Window:AddRecipe(recipeId, count or 1) end
    if not ok and itemId then ok, why = Window:AddMaterialsOf(itemId, count or 1) end
    if not ok and why then HSQ:Print(why) end
  end, "stone")
  b:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -7)
  W.WidenToWords(b)
  W.AttachHelp(b, L["+ Shopping list"], L["Puts what this recipe takes on your shopping list, and opens the list."])
  -- there with something picked; pressable when what it takes is known
  function b:Picked(any, recipeId, itemId)
    local S = HSQ.Shopping
    local known = any and S ~= nil and ((recipeId and S:RecipeMaterials(recipeId) ~= nil)
      or (itemId and S:MaterialsOf(itemId) ~= nil)) or false
    self.known = known and true or false
    self:SetShown(any and true or false)
    self:SetEnabledWhy(self.known, L["The materials of this one are not known."])
  end
  return b
end

local function whoTab(f, ctx)
  local profs, all = {}, {}                     -- shared professions with their crafters, and every shared recipe (set by load)
  local pickedProf, pickedCrafter, pickedRecipe -- what was clicked while browsing
  local prof, crafter, recipe                   -- what those picks point at right now
  local pickedAnswer, pickedMaker, lastAnswer   -- what was clicked in a search's answers
  local answer, maker                           -- the picked answer (a recipe) and its picked crafter
  local show = "all"                            -- which crafters are listed: all, online, cd
  local searching, anyAnswer, stacked, wideAnswers = false, false, false, false
  local detailH = 0                             -- room inside the answer's details card
  local view, showBrowse, showCrafters, showRecipes, showDetails

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Crafters"]),
    W.StatTile(f, icon("hammer", "Trade_BlackSmithing"), L["Professions"]),
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Recipes known"]),
    W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Cooldowns ready"]),
  }

  local search = W.SearchBox(f, 300, L["Type part of an item or recipe name"], function() view() end)
  W.Label(f, L["What do you need?"], search)
  HSQ.Help:Anchor("artisans.who.search", search)
  local clear = W.Button(f, L["Clear"], 64, function()
    search:SetText("")
    view()
  end, "quiet")
  clear:SetPoint("LEFT", search, "RIGHT", 6, 0)
  local ask = W.Button(f, L["Refresh from guild"], 150, function() Professions:AskGuild(true) end, "stone")
  W.AttachHelp(ask, L["Refresh from guild"], L["Asks online guildmates' Hearthsquare for their professions."])

  -- professions
  local profCard = W.Card(f, L["Professions"])
  HSQ.Help:Anchor("artisans.who.professions", profCard)
  local profList = professionList(profCard.body)
  profList.emptyText = L["Nobody has shared a profession yet. Open your profession windows once, and ask guildmates with Hearthsquare to do the same."]
  fill(profList, profCard.body)

  -- the picked profession's crafters
  local crafterCard = W.Card(f, L["Crafters"])
  HSQ.Help:Anchor("artisans.who.crafters", crafterCard)
  local showBtn = W.Cycle(crafterCard.body, 150, CRAFTER_FILTERS, function(v)
    show, pickedRecipe = v, nil
    showCrafters()
    showRecipes()
  end)
  showBtn:SetPoint("TOPLEFT", 0, 0)
  showBtn:SetPoint("RIGHT", crafterCard.body, "RIGHT", 0, 0)
  W.AttachHelp(showBtn, L["Show"], L["Which crafters of this profession are listed."])
  local crafters = crafterList(crafterCard.body)
  fill(crafters, crafterCard.body, 44, 30)
  local whisperBtn = W.Button(crafterCard.body, L["Whisper"], 84, function() if crafter then whisper(crafter.name) end end, "stone")
  whisperBtn:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("artisans.who.whisper", whisperBtn)
  local pageBtn = W.Button(crafterCard.body, L["Social page"], 96, function()
    if crafter then HSQ.MemberCard:Show(crafter.name) end
  end, "quiet")
  pageBtn:SetPoint("LEFT", whisperBtn, "RIGHT", 6, 0)

  -- the picked crafter's recipes
  local recipeCard = W.Card(f, L["Recipes"])
  local recipeSearch = W.SearchBox(recipeCard.body, 160, L["Search their recipes"], function() showRecipes() end)
  recipeSearch:SetPoint("TOPLEFT", 0, 0)
  recipeSearch:SetPoint("RIGHT", recipeCard.body, "RIGHT", 0, 0)
  local recipes = W.RichList(recipeCard.body, 36)
  recipes.rightWidth = 1
  fill(recipes, recipeCard.body, 44, 30)
  local askBtn = W.Button(recipeCard.body, L["Ask for it"], 110, function()
    if crafter and recipe then ctx.order(orderText(recipe.name, crafter.name)) end
  end, "crimson")
  askBtn:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(askBtn, L["Ask for it"], L["Turns it into a crafting order."])
  local shopRecipe = shopButton(recipeCard, function()
    if recipe then return recipe.id, recipe.item, 1 end
  end)

  -- what the search found: a row for each recipe that matches
  local answerCard = W.Card(f, L["Who crafts it"])
  HSQ.Help:Anchor("artisans.who.answers", answerCard)
  local answers = W.RichList(answerCard.body, 40)
  answers.rightWidth = 1
  answers.emptyText = L["No shared recipe matches that. Lists fill in as guildmates with Hearthsquare open their profession windows."]
  fill(answers, answerCard.body)

  -- the picked answer: its crafters and the ways to ask for it
  local detailCard = W.Card(f, L["Details"])
  local db = detailCard.body
  local pick = detail(db)
  local makers = W.RichList(db, 32)
  makers.rightWidth = 66
  local orderBtn = W.Button(db, L["Post an order"], 118, function()
    if answer then ctx.order(wanted(answer)) end
  end, "crimson")
  W.AttachHelp(orderBtn, L["Post an order"], L["Opens the order form with this filled in, for any crafter to take."])
  local askMaker = W.Button(db, L["Whisper"], 84, function()
    if answer and maker and maker.name ~= HSQ.Members.me then
      Util.Whisper(maker.name, string.format(L["Could you craft %s for me?"], wanted(answer)))
    end
  end, "stone")
  W.AttachHelp(askMaker, L["Whisper"], L["Opens a whisper to the picked crafter with the question written for you."])
  local makerPage = W.Button(db, L["Social page"], 96, function()
    if maker then HSQ.MemberCard:Show(maker.name) end
  end, "quiet")
  local shopAnswer = shopButton(detailCard, function()
    if answer then return answer.id, answer.item, 1 end
  end)

  -- for the tests: the parts by name
  f.parts = { search = search, clear = clear, filter = showBtn, professions = profList, crafters = crafters, recipes = recipes,
    answers = answers, details = detailCard, pick = pick, makers = makers, order = orderBtn, whisper = askMaker, page = makerPage,
    shopRecipe = shopRecipe, shopAnswer = shopAnswer }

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
    top = top + 16 -- the search box's label sits above it
    search:ClearAllPoints()
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(top + 1))
    search:SetWidth(math.max(160, math.min(360, w - 150 - GAP - 64 - 6)))
    ask:ClearAllPoints()
    ask:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -top)
    top = top + 24 + GAP
    local rest = h - top
    if searching then
      -- the answers, and beside them the picked one (alone they take the page)
      local leftW = anyAnswer and math.floor((w - GAP) * 0.5) or w
      local rightW = w - leftW - GAP
      place(answerCard, f, 0, top, leftW, rest)
      fitEmpty(answers, leftW - 24)
      wideAnswers = leftW - 24 >= 330
      if anyAnswer then
        place(detailCard, f, leftW + GAP, top, rightW, rest)
        pick:Width(rightW - 24)
        detailH = rest - 46
        -- the third button drops to a second row when the card is narrow
        stacked = rightW - 24 < 118 + 6 + 84 + 6 + 96
        local y = stacked and 30 or 0
        orderBtn:ClearAllPoints()
        orderBtn:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, y)
        askMaker:ClearAllPoints()
        askMaker:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 118 + 6, y)
        makerPage:ClearAllPoints()
        makerPage:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", stacked and 0 or (118 + 6 + 84 + 6), 0)
      end
      return
    end
    if #profs == 0 then
      -- nothing shared yet: the professions card takes the page and says how lists fill in
      place(profCard, f, 0, top, w, rest)
      return
    end
    local avail = w - 2 * GAP
    local profW = math.max(166, math.min(250, math.floor(avail * 0.26)))
    local crafterW = math.floor((avail - profW) / 2)
    local recipeW = avail - profW - crafterW
    place(profCard, f, 0, top, profW, rest)
    place(crafterCard, f, profW + GAP, top, crafterW, rest)
    place(recipeCard, f, profW + crafterW + 2 * GAP, top, recipeW, rest)
    fitEmpty(recipes, recipeW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  -- the numbers, the professions and the recipe list (not redone on every letter typed)
  local function gather()
    local now = Util.Now()
    profs = Professions:ByProfession()
    all = Professions:Recipes()
    learnMadeNames(all)
    local names, people = {}, 0
    for _, p in ipairs(profs) do
      p.online = 0
      p.known, p.total = Professions:Coverage(p.name)
      for _, c in ipairs(p.crafters) do
        c.online = isOnline(c.name)
        if c.online then p.online = p.online + 1 end
        if not names[c.name] then
          names[c.name] = true
          people = people + 1
        end
      end
      table.sort(p.crafters, function(a, b)
        if a.online ~= b.online then return a.online end
        if (a.skill or 0) ~= (b.skill or 0) then return (a.skill or 0) > (b.skill or 0) end
        return a.name < b.name
      end)
    end
    local ready = 0
    for _, c in ipairs(Professions:Cooldowns()) do
      if Professions:Listed(c.name) and c.ready <= now then ready = ready + 1 end
    end
    tiles[1]:Set(people)
    tiles[2]:Set(#profs)
    tiles[3]:Set(#all)
    tiles[4]:Set(ready)
  end

  -- The recipes whose name, or the name of what they make, has the typed text in
  -- it: the ones that start with it first, at most ANSWERS of them, and how many
  -- more there are. One pass over the recipes, not over the members.
  local function find(text)
    local q = text:lower()
    local first, others, n = {}, {}, 0
    for _, e in ipairs(all) do
      local pos = e.lower:find(q, 1, true)
      if not pos and e.item then
        local made = madeName[e.item]
        pos = made and made:find(q, 1, true)
      end
      if pos then
        n = n + 1
        if pos == 1 then
          if #first < ANSWERS then first[#first + 1] = e end
        elseif #others < ANSWERS then
          others[#others + 1] = e
        end
      end
    end
    for _, e in ipairs(others) do
      if #first >= ANSWERS then break end
      first[#first + 1] = e
    end
    return first, n - #first
  end

  -- the picked answer: every crafter with what is known about them
  showDetails = function()
    local e = answer
    if not e then return end
    local now, me = Util.Now(), HSQ.Members.me
    local list = Professions:CraftersOfRecipe(e.id)
    local online = 0
    for _, c in ipairs(list) do
      c.online = isOnline(c.name)
      if c.online then online = online + 1 end
      c.wait = (c.ready and c.ready > now) and 1 or 0
    end
    -- online first, a cooldown that is still running last, then by name
    table.sort(list, function(a, b)
      if a.online ~= b.online then return a.online end
      if a.wait ~= b.wait then return a.wait < b.wait end
      return a.name < b.name
    end)
    maker = nil
    local rows = {}
    for _, c in ipairs(list) do
      local class = classOf(c.name)
      local col = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
      local state = c.online and L["Online"] or L["Offline"]
      local age = ageText(c.t, now)
      local asOf = age and string.format(L["as of %s"], age) or nil
      local skill = c.skill and (L["skill"] .. " " .. tostring(c.skill)) or nil
      local when = c.ready and (readyText(c.ready, now)) or nil
      local tip = { state }
      if skill then tip[#tip + 1] = skill .. (c.max and (" / " .. tostring(c.max)) or "") end
      if when then tip[#tip + 1] = L["Cooldowns"] .. ": " .. when end
      if asOf then tip[#tip + 1] = asOf end
      local row = {
        maker = c, member = c.name, setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end,
        title = c.name, color = col and { col.r, col.g, col.b } or nil,
        line = state .. (asOf and (DOT .. asOf) or ""), right = (skill or "") .. (when and ("\n" .. when) or ""),
        tooltip = { title = c.name, body = table.concat(tip, "\n") }, selected = c.name == pickedMaker,
        onClick = function() pickedMaker = c.name; showDetails() end,
      }
      if row.selected then maker = c end
      rows[#rows + 1] = row
    end
    if not maker and rows[1] then maker, rows[1].selected = rows[1].maker, true end

    -- the thing itself, then the facts
    local d = e.item and Items.Describe(e.item) or nil
    local title = d and d.name or e.name
    local lines = {
      title == e.name and fact(L["Profession"], e.prof) or fact(L["Recipe"], e.name .. DOT .. e.prof),
      fact(L["Crafters"], string.format(L["%d of %d online"], online, #list)),
    }
    local ok, mats = pcall(materialsText, e.id)
    if not ok then mats = nil end
    if mats then lines[#lines + 1] = fact(L["Materials"], mats) end
    pick:Set(d and d.icon or recipeIcon(e.id, nil, e.prof), title, d and qualityColor(d.quality) or nil, lines, 0)
    -- room from the top: the name, the facts, the crafters, the buttons
    local nameH = pick.name:GetStringHeight()
    if type(nameH) ~= "number" then nameH = 16 end
    local headH = math.max(32, nameH) + 8
    local factsH = 30 + (mats and 42 or 0)
    pick.bottom = math.max(0, detailH - headH - factsH)
    pick:Place()
    makers:ClearAllPoints()
    makers:SetPoint("TOPLEFT", db, "TOPLEFT", 0, -(headH + factsH + 4))
    makers:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, (stacked and 62 or 32) + 12)
    makers:SetData(rows)

    askMaker:SetEnabled(maker ~= nil and maker.name ~= me)
    makerPage:SetEnabled(maker ~= nil)
    orderBtn:SetEnabled(not (#list == 1 and list[1].name == me)) -- not for what only I can make
    shopAnswer:Picked(true, e.id, e.item)
  end

  -- the search's answers: a row for each recipe, naming who makes it
  local function showAnswers(matches, extra)
    local cap = wideAnswers and 3 or 2
    local rows = {}
    answer = nil
    for _, e in ipairs(matches) do
      local d = e.item and Items.Describe(e.item) or nil
      local line = crafterNames(e.crafters, cap)
      local row = {
        recipe = e, title = d and d.name or e.name, color = d and qualityColor(d.quality) or nil, line = line,
        link = e.item and ("item:" .. e.item) or nil, tooltip = { title = e.name, body = line },
        selected = e.id == pickedAnswer,
        onClick = function() pickedAnswer, pickedMaker = e.id, nil; view() end,
      }
      if d and d.icon then row.icon = d.icon else row.setIcon = lazyIcon(e.id, nil, e.prof) end
      if row.selected then answer = e end
      rows[#rows + 1] = row
    end
    if not answer and rows[1] then answer, rows[1].selected = rows[1].recipe, true end -- the first until another is clicked
    -- another recipe: its own first crafter
    local id = answer and answer.id or nil
    if id ~= lastAnswer then lastAnswer, pickedMaker = id, nil end
    if extra > 0 then
      rows[#rows + 1] = { icon = icon("search", "INV_Misc_Spyglass_03"), title = string.format(L["and %d more"], extra),
        line = L["Type more letters to narrow the list."] }
    end
    answers:SetData(rows)
    fitEmpty(answers)
    showDetails()
  end

  -- the professions, with how much of each the guild knows
  local function showProfs()
    prof = nil
    for _, p in ipairs(profs) do if p.name == pickedProf then prof = p end end
    prof = prof or profs[1]
    pickedProf = prof and prof.name or nil
    local rows = {}
    for _, p in ipairs(profs) do
      local line = string.format(L["%d of %d online"], p.online, #p.crafters)
      local cover = p.total > 0 and string.format(L["%d of %d recipes"], p.known, p.total) or nil
      rows[#rows + 1] = {
        icon = profIcon(p.name), title = p.name, line = line, cover = cover, known = p.known, total = p.total,
        tip = cover and (line .. "\n" .. cover .. "\n" .. L["Recipes at least one guildmate knows, out of all the game lists for this profession."]) or line,
        selected = p == prof,
        onClick = function() pickedProf, pickedCrafter, pickedRecipe = p.name, nil, nil; showBrowse() end,
      }
    end
    profList:SetData(rows)
  end

  -- the picked profession's crafters, the ones the filter lets through
  showCrafters = function()
    local now, me = Util.Now(), HSQ.Members.me
    local shown = {}
    for _, c in ipairs(prof and prof.crafters or {}) do
      if show == "all" or (show == "online" and c.online) or (show == "cd" and c.cd ~= nil and c.cd <= now) then
        shown[#shown + 1] = c
      end
    end
    crafter = nil
    for _, c in ipairs(shown) do if c.name == pickedCrafter then crafter = c end end
    crafter = crafter or shown[1] -- the first until another is clicked
    pickedCrafter = crafter and crafter.name or nil
    local rows = {}
    for _, c in ipairs(shown) do
      local age = ageText(c.t, now)
      local tip = (c.online and L["Online"] or L["Offline"]) .. "\n"
        .. L["skill"] .. " " .. tostring(c.skill or "?") .. " / " .. tostring(c.max) .. "\n"
        .. (c.recipes > 0 and string.format(L["Recipes: %d"], c.recipes) or L["Hasn't shared a recipe list yet."])
      if c.cd then tip = tip .. "\n" .. L["Cooldowns"] .. ": " .. (readyText(c.cd, now)) end
      if c.t then tip = tip .. "\n" .. string.format(L["as of %s"], date("%d %b %H:%M", c.t)) end
      rows[#rows + 1] = {
        name = c.name, member = c.name, class = classOf(c.name), online = c.online, skill = c.skill, max = c.max, recipes = c.recipes, age = age,
        line = string.format(L["Recipes: %d"], c.recipes) .. (age and (DOT .. age) or ""),
        tip = tip, selected = c == crafter,
        onClick = function() pickedCrafter, pickedRecipe = c.name, nil; showCrafters(); showRecipes() end,
      }
    end
    crafters.emptyText = (show == "online" and L["No crafter of this profession is online."])
      or (show == "cd" and L["No crafter of this profession has a cooldown ready."]) or nil
    crafters:SetData(rows)
    whisperBtn:SetEnabled(crafter ~= nil and crafter.name ~= me)
    pageBtn:SetEnabled(crafter ~= nil)
  end

  -- the picked crafter's recipes (this alone is redone while their search box is typed in)
  showRecipes = function()
    local now, me = Util.Now(), HSQ.Members.me
    recipe = nil
    local rows = {}
    local filter = Util.Trim(recipeSearch:GetText() or ""):lower()
    if crafter and prof then
      for _, r in ipairs(Professions:RecipesOf(crafter.name, prof.name)) do
        if filter == "" or r.name:lower():find(filter, 1, true) then
          -- how many guildmates know it
          local e = Professions:Recipe(r.id)
          local n = e and #e.crafters or 1
          local line = n > 1 and string.format(L["%d crafters in the guild"], n) or L["Only crafter in the guild"]
          if r.ready then line = line .. DOT .. (readyText(r.ready, now)) end
          local row = {
            recipe = r,
            setIcon = lazyIcon(r.id, r.item, prof.name), title = r.name, line = line,
            link = r.item and ("item:" .. r.item) or nil, tooltip = { title = r.name, body = line },
            selected = r.id == pickedRecipe,
            onClick = function() pickedRecipe = r.id; showRecipes() end,
          }
          if row.selected then recipe = r end
          rows[#rows + 1] = row
        end
      end
      if not recipe and rows[1] then recipe, rows[1].selected = rows[1].recipe, true end
    end
    if crafter and crafter.recipes == 0 then
      recipes.emptyText = L["No recipe list from them yet. It arrives after they open their profession window with Hearthsquare."]
    elseif filter ~= "" then
      recipes.emptyText = L["No recipe matches."]
    else
      recipes.emptyText = nil
    end
    recipes:SetData(rows)
    fitEmpty(recipes)
    askBtn:SetEnabled(recipe ~= nil and crafter ~= nil and crafter.name ~= me)
    shopRecipe:Picked(recipe ~= nil, recipe and recipe.id, recipe and recipe.item)
  end

  -- professions, crafters and recipes: the first of each is picked until another is clicked
  showBrowse = function()
    showProfs()
    showCrafters()
    showRecipes()
  end

  view = function()
    local text = Util.Trim(search:GetText() or "")
    searching = text ~= ""
    local matches, extra = {}, 0
    if searching then matches, extra = find(text) end
    anyAnswer = #matches > 0
    layout()
    clear:SetShown(searching)
    answerCard:SetShown(searching)
    detailCard:SetShown(searching and anyAnswer)
    profCard:SetShown(not searching)
    crafterCard:SetShown(not searching and #profs > 0)
    recipeCard:SetShown(not searching and #profs > 0)
    if searching then showAnswers(matches, extra) else showBrowse() end
  end

  function f:Refresh()
    gather()
    view()
  end
  f:SetScript("OnShow", function() Professions:AskGuild(false) end)
end

---------------------------------------------------------------------------
-- Crafting orders: the orders, the picked one with what you can do about it,
-- and the form to post one
---------------------------------------------------------------------------
local FORM_H = 150

local function ordersTab(f, ctx)
  local selectedId, selected   -- the picked order (the first until another is clicked)
  local chosen                 -- which of its takers crafted it (when several took it)

  local tiles = {
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Open orders"]),
    W.StatTile(f, icon("hammer", "Trade_BlackSmithing"), L["You are crafting"]),
    W.StatTile(f, icon("quill", "INV_Misc_Note_01"), L["Your orders"]),
    W.StatTile(f, icon("crowncoin", "INV_Misc_Coin_02"), L["Free to spend"]),
  }

  HSQ.Help:Anchor("artisans.orders.tiles", tiles[1], tiles[4])

  local card = W.Card(f, L["Crafting orders"])
  HSQ.Help:Anchor("artisans.orders.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 96
  list.emptyText = L["No crafting orders. Post one to ask a guildmate to craft for you."]
  fill(list, card.body)

  -- the picked order
  local details = W.Card(f, L["Details"])
  HSQ.Help:Anchor("artisans.orders.details", details)
  local db = details.body
  local pick = detail(db)
  local who = W.Cycle(db, 170, {}, function(v) chosen = v end)
  who:SetPoint("BOTTOMLEFT", 0, 34)
  W.Label(db, L["Who crafted it?"], who)
  local take = W.Button(db, L["I'll craft it"], 110, function()
    if selected then Contracts:AcceptCraft(selected.id); f:Refresh() end
  end, "crimson")
  HSQ.Help:Anchor("artisans.orders.take", take)
  local done = W.Button(db, L["Received"], 100, function()
    if not selected or selected.by ~= HSQ.Members.me then HSQ:Print(L["Pick one of your own orders."]) return end
    local crafter = (chosen and selected.accepted[chosen]) and chosen or next(selected.accepted)
    if not crafter then HSQ:Print(L["Nobody has taken this order yet."]) return end
    Contracts:CompleteCraft(selected.id, crafter)
    f:Refresh()
  end, "crimson")
  W.AttachHelp(done, L["Received"], L["Confirms you got the item. The crafter is then paid Crowns by an officer."])
  local pay = W.Button(db, L["Pay crafter"], 110, function()
    if selected and selected.status == "done" then Contracts:Pay(selected, true); f:Refresh() end
  end, "crimson")
  -- an officer who will not pay a finished order closes it instead: nobody is
  -- paid and the reward goes back to its poster (version 1.1.0)
  local decline = W.Button(db, L["Decline"], 90, function()
    local c = selected
    if not (c and c.status == "done") then return end
    W.Confirm("HSQ_CRAFTDECLINE", L["Decline this request? Nobody is paid and the bounty goes back to its poster. This cannot be undone."], function()
      local ok, why = Contracts:Decline(c, true)
      if not ok then HSQ:Print(L["Couldn't save: "] .. tostring(why or "?")) end
      f:Refresh()
    end)
  end, "stone")
  -- what the picked order asks for (the recipe it names, the item, how many): its materials onto my shopping list
  local shopFor = {}
  local shopOrder = shopButton(details, function() return shopFor.recipe, shopFor.item, shopFor.count end)
  f.shopOrder = shopOrder
  local cancel = W.Button(db, L["Cancel"], 80, function()
    local c = selected
    if not (c and c.by == HSQ.Members.me) then return end
    -- a paid or cancelled order is settled
    if c.status ~= "open" and c.status ~= "done" then return end
    W.Confirm("HSQ_CRAFTCANCEL", L["Cancel this crafting order?"], function() Contracts:CancelCraft(c.id); f:Refresh() end)
  end, "stone")

  -- post an order
  local form = W.Card(f, L["Post an order"])
  HSQ.Help:Anchor("artisans.orders.form", form)
  local fb = form.body
  local whatBox = W.LinkBox(fb, 200)
  whatBox:SetPoint("TOPLEFT", 0, -16)
  whatBox:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  if whatBox.SetMaxBytes then whatBox:SetMaxBytes(200) end -- the guild's records take 200
  W.Label(fb, L["What do you need crafted?"], whatBox)
  W.AttachHelp(whatBox, L["What do you need crafted?"], L["Type it, or shift-click an item to link it."])
  local rewardBox = W.EditBox(fb, 80)
  rewardBox:SetNumeric(true)
  rewardBox:SetMaxLetters(5)
  rewardBox:SetPoint("TOPLEFT", whatBox, "BOTTOMLEFT", 0, -24)
  W.Label(fb, L["Crowns offered"], rewardBox)
  -- From version 1.1.0 on a reward has a ceiling: what the guild pays for a
  -- crafting order. A larger number typed here becomes the ceiling.
  rewardBox:HookScript("OnTextChanged", function(self, typed)
    if not typed then return end
    local most = Contracts.BountyMax and Contracts.BountyMax(nil, true) or nil
    local n = tonumber(self:GetText() or "")
    if most and n and n > most then self:SetText(tostring(most)) end
  end)
  W.AttachHelp(rewardBox, function()
    local body = L["Your own Crowns for the crafter, on top of the guild's reward. They are set aside until the order is done."]
    local most = Contracts.BountyMax and Contracts.BountyMax(nil, true) or nil
    if most then
      body = body .. "\n" .. string.format(L["At most %s here: as much again as the guild pays."], HSQ.Crowns.Text(most))
        .. "\n" .. string.format(L["If nobody takes the request in %d days, the bounty goes back to you."], math.floor(HSQ.Crowns.BOUNTY_LIFE / 86400))
    end
    return L["Crowns offered"], body
  end)
  tabOrder(whatBox, rewardBox)
  local post = W.Button(fb, L["Post order"], 120, function()
    local what = Util.Trim(whatBox:GetText() or "")
    if what == "" then HSQ:Print(L["Say what you need crafted first."]) return end
    local e, why = Contracts:PostCraft(what, tonumber(rewardBox:GetText() or "") or 0)
    if not e then HSQ:Print(L["Couldn't post: "] .. tostring(why or "?")) return end
    whatBox:SetText("")
    rewardBox:SetText("")
    if type(e) == "table" and type(e.d) == "table" then selectedId = e.d.id end
    f:Refresh()
  end, "crimson")
  post:SetPoint("LEFT", rewardBox, "RIGHT", 8, 0)
  local spare = W.Text(fb, "", "GameFontDisableSmall")
  spare:SetPoint("TOPLEFT", rewardBox, "BOTTOMLEFT", 2, -8)
  spare:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  spare:SetWordWrap(false)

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
    local leftW = math.floor((w - GAP) * 0.54)
    local x, rightW = leftW + GAP, w - leftW - GAP
    local formH = math.min(FORM_H, rest)
    place(card, f, 0, top, leftW, rest)
    place(details, f, x, top, rightW, rest - formH - GAP)
    place(form, f, x, top + rest - formH, rightW, formH)
    pick:Width(rightW - 24)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    -- a recipe handed over from another tab goes into the form; an order just posted there is picked
    if ctx.prefill then
      whatBox:SetText(ctx.prefill)
      ctx.prefill = nil
    end
    if ctx.showOrder then selectedId, ctx.showOrder = ctx.showOrder, nil end
    layout()
    local me = HSQ.Members.me
    local can = HSQ.Permissions:Can("store.manage") and true or false
    local orders = Contracts:CraftOrders()

    -- an order's picture: the item linked in it, or the recipe it names
    local index, memo = nil, {}
    local function picture(what)
      local hit = memo[what]
      if hit then return hit[1], hit[2], hit[3] end
      local tex, link, recipeId
      link = Items.LinksIn(what)[1]
      if link then
        tex = Items.Describe(link).icon or QUESTION
      else
        index = index or recipeIndex()
        local text = what:lower()
        local e = index[Util.Trim((text:gsub("%s*%b()%s*$", "")))]
        if not e then
          -- the longest recipe name the text mentions
          local best
          for key, x in pairs(index) do
            if #key >= 6 and text:find(key, 1, true) and (not best or #key > #best or (#key == #best and key < best)) then
              best, e = key, x
            end
          end
        end
        if e then
          tex, link = recipeIcon(e.id, e.item, e.prof), e.item and ("item:" .. e.item) or nil
          recipeId = e.id
        else
          tex = icon("scroll", "INV_Scroll_03")
        end
      end
      memo[what] = { tex, link, recipeId }
      return tex, link, recipeId
    end

    local rows, picked = {}, nil
    local open, crafting, mine = 0, 0, 0
    local function add(c)
      local names = {}
      for n in pairs(c.accepted) do names[#names + 1] = n end
      table.sort(names)
      local long, short
      if c.status == "open" then
        long = #names > 0 and (L["taken by "] .. table.concat(names, ", ")) or L["open"]
        short = #names > 0 and L["taken"] or L["open"]
        open = open + 1
        if c.accepted[me] then crafting = crafting + 1 end
      elseif c.status == "done" then
        long, short = L["done, unpaid"], L["done, unpaid"]
      elseif c.status == "declined" then
        long, short = L["declined"], L["declined"]
      else
        long, short = L["paid"], L["paid"]
      end
      if c.by == me and c.status ~= "paid" and c.status ~= "declined" then mine = mine + 1 end
      local reward = c.status == "declined" and 0 or (c.reward or 0)
      local row = {
        order = c, takers = names, status = long,
        setIcon = function(tex)
          tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
          tex:SetTexture((picture(c.what)))
        end,
        title = c.what, line = c.by .. DOT .. date("%d %b", c.t),
        right = (reward > 0 and (HSQ.Util.Plural(reward, L["1 Crown"], L["%d Crowns"]) .. "\n") or "") .. short,
        link = Items.LinksIn(c.what)[1], tooltip = { title = c.what, body = c.by .. DOT .. long },
        onClick = function() selectedId = c.id; f:Refresh() end,
      }
      if c.id == selectedId then picked = row end
      rows[#rows + 1] = row
    end
    -- the ones still to do first, then the finished ones (cancelled orders are not shown)
    for _, c in ipairs(orders) do if c.status == "open" or c.status == "done" then add(c) end end
    for _, c in ipairs(orders) do if c.status == "paid" or c.status == "declined" then add(c) end end
    picked = picked or rows[1]
    selected = picked and picked.order or nil
    selectedId = selected and selected.id or nil
    if picked then picked.selected = true end
    list:SetData(rows)
    fitEmpty(list)

    local free = me and HSQ.Crowns:Available(me) or 0
    tiles[1]:Set(open)
    tiles[2]:Set(crafting)
    tiles[3]:Set(mine)
    tiles[4]:Set(free)
    spare:SetText(HSQ.Util.Plural(free, L["You have 1 Crown to spend."], L["You have %d Crowns to spend."]))

    -- the picked order and what applies to it now
    local c = selected
    if not c then
      pick:Set(icon("scroll", "INV_Scroll_03"), L["How crafting orders work"], nil,
        L["Post what you need and the Crowns you offer. A crafter takes the order and hands you the item, you confirm with Received, and an officer pays the crafter."])
      who:Hide()
      if who.label then who.label:Hide() end
      lineUp(db, { { take, 110, false }, { done, 100, false }, { pay, 110, false }, { decline, 90, false }, { cancel, 80, false } })
      shopFor.recipe, shopFor.item, shopFor.count = nil, nil, nil
      shopOrder:Picked(false)
      return
    end
    local takers = picked.takers
    if not (chosen and c.accepted[chosen]) then chosen = takers[1] end
    local isOpen, isMine = c.status == "open", c.by == me
    local guild = tonumber(HSQ.Crowns:Config().craft) or 0
    local declined = c.status == "declined" -- nobody is paid for it
    local lines = { fact(L["Posted by"], c.by .. DOT .. W.When(c.t)) }
    if not declined then
      lines[#lines + 1] = fact(L["Reward"], HSQ.Util.Plural(c.reward or 0, L["1 Crown"], L["%d Crowns"]))
      if guild > 0 then lines[#lines + 1] = fact(L["Guild reward"], HSQ.Util.Plural(guild, L["1 Crown"], L["%d Crowns"])) end
    end
    lines[#lines + 1] = fact(L["Status"], picked.status)
    if declined then
      lines[#lines + 1] = L["An officer declined this request. Nobody was paid and the bounty went back to its poster."]
    end
    -- several crafters took it: say who made it before confirming (that question
    -- sits under the facts, so there is no hint line then)
    local ask = isOpen and isMine and #takers > 1
    if ask then
      chosen = chosen or takers[1]
    elseif isOpen and isMine then
      lines[#lines + 1] = #takers > 0 and L["Confirms you got the item. The crafter is then paid Crowns by an officer."]
        or L["Nobody has taken this order yet."]
    elseif isOpen and c.accepted[me] then
      lines[#lines + 1] = L["You took this order. Hand the item over, then they confirm it."]
    elseif c.status == "done" and not can then
      lines[#lines + 1] = L["Waiting for an officer to pay the crafter."]
    end
    who:SetShown(ask)
    if who.label then who.label:SetShown(ask) end
    if ask then
      local options = {}
      for _, n in ipairs(takers) do options[#options + 1] = { value = n, label = n } end
      who:SetOptions(options)
      who:SetValue(chosen)
    end
    pick:Set((picture(c.what)), c.what, nil, lines, ask and 78 or 32)
    -- "20 x Major Mana Potion": the materials for all twenty
    local _, itemLink, recipeId = picture(c.what)
    shopFor.recipe, shopFor.item = recipeId, itemLink and Items.IdFromLink(itemLink) or nil
    shopFor.count = math.max(1, math.min(9999, tonumber(c.what:match("^%s*(%d+)%s*x%s")) or 1))
    shopOrder:Picked(true, shopFor.recipe, shopFor.item)
    lineUp(db, {
      { take, 110, isOpen and not isMine and not c.accepted[me] },
      { done, 100, isOpen and isMine },
      { pay, 110, c.status == "done" and can },
      { decline, 90, c.status == "done" and can and HSQ.Crowns.NewRules and HSQ.Crowns.NewRules() or false },
      { cancel, 80, isOpen and isMine },
    })
    done:SetEnabled(#takers > 0)
  end
end

---------------------------------------------------------------------------
-- Upgrades for me: gear a guildmate can craft that beats what I wear
---------------------------------------------------------------------------
local function upgradesTab(f, ctx)
  local selectedKey, selected
  local any = false

  local tiles = {
    W.StatTile(f, icon("star", "INV_Misc_Note_01"), L["Upgrades found"]),
    W.StatTile(f, icon("laurel", "Spell_ChargePositive"), L["Biggest gain"]),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Crafters online"]),
  }

  HSQ.Help:Anchor("artisans.upgrades.tiles", tiles[1], tiles[3])

  local card = W.Card(f, L["Upgrades for me"])
  HSQ.Help:Anchor("artisans.upgrades.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 100
  list.emptyText = L["No crafted upgrades yet. When guildmates share their professions, the gear they can craft is compared with what you wear, and anything better shows here."]
  fill(list, card.body)

  local details = W.Card(f, L["Details"])
  local db = details.body
  local pick = detail(db)
  local order = W.Button(db, L["Ask for it"], 110, function()
    if not selected then return end
    local e, why = Contracts:PostCraft(selected.recipe .. " (" .. selected.crafter .. ")", 0)
    if not e then HSQ:Print(L["Couldn't post: "] .. tostring(why or "?")) return end
    -- show it where it now is
    ctx.show(type(e) == "table" and type(e.d) == "table" and e.d.id or nil)
  end, "crimson")
  order:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("artisans.upgrades.order", order)
  W.AttachHelp(order, L["Ask for it"], L["Turns it into a crafting order."])
  local whisperBtn = W.Button(db, L["Whisper"], 90, function() if selected then whisper(selected.crafter) end end, "stone")
  whisperBtn:SetPoint("LEFT", order, "RIGHT", 6, 0)

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    -- with nothing found the list takes the page and says how upgrades appear
    local leftW = any and math.floor((w - GAP) * 0.58) or w
    place(card, f, 0, top, leftW, h - top)
    place(details, f, leftW + GAP, top, w - leftW - GAP, h - top)
    pick:Width(w - leftW - GAP - 24)
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    local rows, picked = {}, nil
    local best, crafters, online = 0, {}, 0
    for _, u in ipairs(Professions:UpgradesForMe()) do
      if Professions:Listed(u.crafter) then
        local d = Items.Describe(u.item or u.link)
        local gain = u.ilvl - u.worn
        local slot = u.slot and HSQ.Gear.SLOT_NAMES[u.slot]
        local key = tostring(u.item or u.link)
        if gain > best then best = gain end
        if not crafters[u.crafter] then
          crafters[u.crafter] = true
          if isOnline(u.crafter) then online = online + 1 end
        end
        local row = {
          up = u, gain = gain, slot = slot and L[slot] or nil, icon = d.icon, color = qualityColor(d.quality),
          title = d.name or Items.Label(u.item or u.link),
          line = (slot and (L[slot] .. DOT) or "") .. u.crafter .. DOT .. onlineWord(u.crafter),
          right = string.format(L["Item level %d"], u.ilvl) .. "\n+" .. gain,
          link = u.item and ("item:" .. u.item) or (type(u.link) == "string" and u.link:find("|H") and u.link or nil),
          onClick = function() selectedKey = key; f:Refresh() end,
        }
        if key == selectedKey then picked = row end
        rows[#rows + 1] = row
      end
    end
    picked = picked or rows[1] -- the biggest gain unless another was clicked
    selected = picked and picked.up or nil
    selectedKey = selected and tostring(selected.item or selected.link) or nil
    if picked then picked.selected = true end
    any = #rows > 0
    details:SetShown(any)
    layout()
    list:SetData(rows)
    fitEmpty(list)
    tiles[1]:Set(#rows)
    tiles[2]:Set(best > 0 and ("+" .. best) or "-")
    tiles[3]:Set(online)

    local u = selected
    if not u then return end
    local lines = {
      (picked.slot and (picked.slot .. DOT) or "") .. string.format(L["Item level %d"], u.ilvl),
      fact(L["You wear"], u.wornLink and (u.wornLink .. " (" .. u.worn .. ")") or L["Nothing in this slot"]),
      fact(L["Gain"], HSQ.Util.Plural(picked.gain, L["+1 item level"], L["+%d item levels"])),
      fact(L["Crafter"], u.crafter .. DOT .. onlineWord(u.crafter)),
      fact(L["Recipe"], u.recipe .. (u.prof and (DOT .. u.prof) or "")),
    }
    pick:Set(picked.icon, picked.title, picked.color, lines, 32)
    whisperBtn:SetEnabled(u.crafter ~= HSQ.Members.me)
  end
end

---------------------------------------------------------------------------
-- Cooldowns: shared cooldown crafts, the ready ones first
---------------------------------------------------------------------------
local function cooldownsTab(f, ctx)
  local selectedKey, selected
  local any = false

  local tiles = {
    W.StatTile(f, icon("check", "INV_Misc_PocketWatch_01"), L["Ready now"]),
    W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Ready today"]),
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Cooldowns shared"]),
  }

  HSQ.Help:Anchor("artisans.cooldowns.tiles", tiles[1], tiles[3])

  local card = W.Card(f, L["Cooldowns"])
  HSQ.Help:Anchor("artisans.cooldowns.list", card)
  local list = W.RichList(card.body, 40)
  list.rightWidth = 90
  list.emptyText = L["Shared cooldowns (transmutes, Mooncloth...) show here."]
  fill(list, card.body)

  local details = W.Card(f, L["Details"])
  local db = details.body
  local pick = detail(db)
  local order = W.Button(db, L["Ask for it"], 110, function()
    if selected then ctx.order(orderText(selected.recipe, selected.name)) end
  end, "crimson")
  order:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("artisans.cooldowns.order", order)
  W.AttachHelp(order, L["Ask for it"], L["Turns it into a crafting order."])
  local whisperBtn = W.Button(db, L["Whisper"], 90, function() if selected then whisper(selected.name) end end, "stone")
  whisperBtn:SetPoint("LEFT", order, "RIGHT", 6, 0)
  -- the third button drops to a second row when the card is narrow (see layout)
  local pageBtn = W.Button(db, L["Social page"], 110, function()
    if selected then HSQ.MemberCard:Show(selected.name) end
  end, "quiet")
  local stacked = false

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local leftW = any and math.floor((w - GAP) * 0.58) or w
    local rightW = w - leftW - GAP
    place(card, f, 0, top, leftW, h - top)
    place(details, f, leftW + GAP, top, rightW, h - top)
    pick:Width(rightW - 24)
    stacked = rightW - 24 < 110 + 6 + 90 + 6 + 110
    pageBtn:ClearAllPoints()
    if stacked then
      order:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 30)
      pageBtn:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 0)
    else
      order:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 0)
      pageBtn:SetPoint("LEFT", whisperBtn, "RIGHT", 6, 0)
    end
    fitEmpty(list, leftW - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    local now = Util.Now()
    local rows, picked = {}, nil
    local ready, today = 0, 0
    -- one person's recipes that share a cooldown (ten Transmutes) come back at the same moment: one row
    -- soonest first, so the ready ones lead
    local groups = Professions.GroupCooldowns(Professions:Cooldowns(), function(c) return Professions:Listed(c.name) end)
    for _, grp in ipairs(groups) do
      local c = grp.cd
      do
        local when, isReady = readyText(c.ready, now)
        if isReady then ready = ready + 1 elseif c.ready - now <= DAY then today = today + 1 end
        local key = c.name .. "\n" .. c.prof .. "\n" .. tostring(c.id)
        local more = #grp.recipes - 1
        local title = more > 0 and string.format(L["%s and %d more"], c.recipe, more) or c.recipe
        local row = {
          cd = c, when = when, isReady = isReady,
          setIcon = lazyIcon(c.id, c.item, c.prof), title = title,
          line = c.name .. DOT .. c.prof .. DOT .. onlineWord(c.name), right = when,
          link = c.item and ("item:" .. c.item) or nil,
          tooltip = { title = title, body = c.name .. DOT .. when .. (more > 0 and ("\n" .. table.concat(grp.recipes, "\n")) or "") },
          onClick = function() selectedKey = key; f:Refresh() end,
        }
        if key == selectedKey then picked = row end
        rows[#rows + 1] = row
      end
    end
    picked = picked or rows[1]
    selected = picked and picked.cd or nil
    selectedKey = selected and (selected.name .. "\n" .. selected.prof .. "\n" .. tostring(selected.id)) or nil
    if picked then picked.selected = true end
    any = #rows > 0
    details:SetShown(any)
    layout()
    list:SetData(rows)
    fitEmpty(list)
    tiles[1]:Set(ready)
    tiles[2]:Set(today)
    tiles[3]:Set(#rows)

    local c = selected
    if not c then return end
    local lines = {
      fact(L["Crafter"], c.name .. DOT .. onlineWord(c.name)),
      fact(L["Profession"], c.prof),
      -- ("Ready: Yes", not "Ready: Ready now")
      fact(L["Ready"], picked.isReady and L["Yes"] or (picked.when .. DOT .. W.When(c.ready))),
    }
    pick:Set(recipeIcon(c.id, c.item, c.prof), c.recipe, nil, lines, stacked and 62 or 32)
    local other = c.name ~= HSQ.Members.me
    order:SetEnabled(other)
    whisperBtn:SetEnabled(other)
  end
end

---------------------------------------------------------------------------
-- Recipe book: every recipe the game listed for a profession, how many of the
-- guildmates who shared that profession know it, and who still needs it. Also
-- the recipe scrolls I carry that a guildmate needs. Nothing here opens, pings
-- or sends by itself (docs/RECIPES-PLAN.md).
---------------------------------------------------------------------------
local OLD_LIST = 7 * DAY -- a shared list older than this says how old it is
local TICK, CROSS = "Interface\\RaidFrame\\ReadyCheck-Ready", "Interface\\RaidFrame\\ReadyCheck-NotReady"
local function mark(path) return "|T" .. path .. ":12:12|t " end
local function starMark() return "|T" .. icon("star", "Spell_Holy_SurgeOfLight") .. ":12:12|t" end
local BAG_MARK = "|T" .. ICONS .. "INV_Misc_Bag_08:12:12|t"
local BOOK_FILTERS = { { value = "all", label = "All recipes" }, { value = "nobody", label = "Nobody knows yet" },
  { value = "some", label = "Not everyone knows" }, { value = "wanted", label = "Wanted" }, { value = "carried", label = "Scrolls I carry" } }

-- "1 of 3 know it", "Nobody knows it yet", or nil when nobody shared the profession.
local function knowText(know, total)
  if (tonumber(total) or 0) <= 0 then return nil end
  if know <= 0 then return L["Nobody knows it yet"] end
  return string.format(L["%d of %d know it"], know, total)
end

-- "Where to get it": every way to a recipe as rows of a list (Guild/RecipeSources.lua).
-- The hover says whether players saw it in Forever or only the Classic data has it.
-- Shift-click puts one into the chat box.
local function wayRows(id, name)
  local rows = {}
  for _, r in ipairs(id and HSQ.RecipeSources.Of(id) or {}) do
    local word = r.seen and L["Players saw this in Forever (ForeverDB.net)."]
      or ((r.kind == "vendor" or r.kind == "drop" or r.kind == "world") and L["From the Classic data. It may differ in Forever."]) or nil
    local body = {}
    if r.line ~= "" then body[#body + 1] = r.line end
    if r.right ~= "" then body[#body + 1] = string.format(L["Chance: %s"], r.right) end
    if word then body[#body + 1] = word end
    if r.kind ~= "none" then body[#body + 1] = L["Shift-click puts this into your chat."] end
    rows[#rows + 1] = { icon = r.icon, title = r.title, line = r.line, right = r.right, way = r,
      tooltip = { title = r.title, body = table.concat(body, "\n") },
      onClick = function()
        if r.kind ~= "none" and type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then Util.LinkInChat(HSQ.RecipeSources.Say(name, r)) end
      end }
  end
  return rows
end
-- (the list goes back to its top only for another recipe, not when the page redraws itself)
local function showWays(ways, id, name)
  if ways.of ~= id then ways.of, ways.offset = id, 0 end
  ways:SetData(wayRows(id, name))
end
local function wayList(parent)
  local ways = W.RichList(parent, 36)
  ways.rightWidth = 48
  ways.emptyText = L["The Hearthsquare Loot Data add-on knows where recipes come from. It is not switched on."]
  return ways
end

local function bookTab(f, ctx)
  local books = {}                       -- Professions:Books(), each with its recipes (set by gather)
  local carriedBy = {}                   -- [recipe] = the scroll of it I carry that somebody needs
  local privateCount = 0
  local show = "all"
  local pickedProf, pickedRecipe, pickedMember
  local prof, recipe, member             -- what those picks point at right now
  local whoH = 0                         -- room inside the "Who knows it" card
  local stacked = false                  -- its third button stands on a row of its own
  local showWho, view

  local tiles = {
    W.StatTile(f, icon("hammer", "Trade_BlackSmithing"), L["Professions in the book"]),
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Recipes"]),
    W.StatTile(f, icon("search", "INV_Misc_Spyglass_03"), L["Nobody knows yet"]),
    W.StatTile(f, icon("bag", "INV_Misc_Bag_08"), L["Scrolls a guildmate needs"]),
  }
  HSQ.Help:Anchor("artisans.book.tiles", tiles[1], tiles[4])
  W.AttachHelp(tiles[4], L["Scrolls a guildmate needs"],
    L["Recipe scrolls in your bags that a guildmate with that profession has not learned. Your bank counts as it was when you last stood at it."])

  local search = W.SearchBox(f, 240, L["Type part of a recipe name"], function() view(true) end)
  W.Label(f, L["Find a recipe"], search)
  HSQ.Help:Anchor("artisans.book.search", search)
  local showBtn = W.Cycle(f, 170, BOOK_FILTERS, function(v) show = v; view(true) end)
  W.Label(f, L["Show"], showBtn)
  W.AttachHelp(showBtn, L["Show"], L["Which recipes are listed: all of them, the ones nobody knows, the ones somebody still needs, the ones somebody marked as wanted, or the ones whose scroll you carry."])
  local ask = W.Button(f, L["Refresh from guild"], 150, function() Professions:AskGuild(true) end, "stone")
  W.AttachHelp(ask, L["Refresh from guild"], L["Asks online guildmates' Hearthsquare for their professions."])

  local profCard = W.Card(f, L["Professions"])
  HSQ.Help:Anchor("artisans.book.professions", profCard)
  local profList = professionList(profCard.body)
  profList.emptyText = L["No recipe list yet. Open your profession windows once, and ask guildmates with Hearthsquare to do the same."]
  fill(profList, profCard.body)

  local recipeCard = W.Card(f, L["Recipes"])
  HSQ.Help:Anchor("artisans.book.recipes", recipeCard)
  local recipes = W.RichList(recipeCard.body, 36)
  recipes.rightWidth = 30
  fill(recipes, recipeCard.body)

  local whoCard = W.Card(f, L["Who knows it"])
  HSQ.Help:Anchor("artisans.book.who", whoCard)
  local wb = whoCard.body
  local pick = detail(wb)
  local people = W.RichList(wb, 44)
  people.rightWidth = 30
  people.wrapLines = true
  local note = wrapped(wb, "GameFontDisableSmall")
  -- the same card's other face: where to get the picked recipe
  local ways = wayList(wb)
  local face = "who"
  local waysBtn
  waysBtn = W.Button(wb, L["Where to get it"], 116, function()
    face = face == "who" and "ways" or "who"
    showWho()
  end, "stone")
  waysBtn:SetPoint("BOTTOMRIGHT", 0, 0)
  local whisperBtn = W.Button(wb, L["Whisper"], 84, function()
    if not member or member.name == HSQ.Members.me then return end
    local scroll = recipe and carriedBy[recipe.id]
    -- I carry the scroll and they need it: the question is written for me
    if scroll and not member.knows then
      Util.Whisper(member.name, string.format(L["I have %s. Do you still need it?"], scroll.link or scroll.name))
    else
      whisper(member.name)
    end
  end, "stone")
  whisperBtn:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(whisperBtn, L["Whisper"], L["Opens a whisper to the picked guildmate. When you carry the scroll and they need it, the question is written for you."])
  local pageBtn = W.Button(wb, L["Social page"], 96, function()
    if member then HSQ.MemberCard:Show(member.name) end
  end, "quiet")
  pageBtn:SetPoint("LEFT", whisperBtn, "RIGHT", 6, 0)

  -- for the tests: the parts by name
  f.parts = { tiles = tiles, search = search, filter = showBtn, professions = profList, recipes = recipes, people = people,
    pick = pick, note = note, whisper = whisperBtn, page = pageBtn, ways = ways, waysButton = waysBtn }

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
      -- the longer labels read whole in a narrow window
      local room = math.floor((w - GAP * (#tiles - 1)) / #tiles) - 58
      for _, t in ipairs(tiles) do W.FitText(t.label, room, 8) end
    end
    top = top + 16 -- the labels sit above the boxes
    local searchW = math.max(140, math.min(300, w - 170 - 150 - 2 * GAP))
    search:ClearAllPoints()
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(top + 1))
    search:SetWidth(searchW)
    showBtn:ClearAllPoints()
    showBtn:SetPoint("TOPLEFT", f, "TOPLEFT", searchW + GAP, -top)
    ask:ClearAllPoints()
    ask:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -top)
    top = top + 24 + GAP
    local rest = h - top
    if #books == 0 then
      -- nothing shared yet: the professions card takes the page and says how lists fill in
      place(profCard, f, 0, top, w, rest)
      return
    end
    local avail = w - 2 * GAP
    local profW = math.max(166, math.min(250, math.floor(avail * 0.26)))
    local recipeW = math.floor((avail - profW) / 2)
    local whoW = avail - profW - recipeW
    place(profCard, f, 0, top, profW, rest)
    place(recipeCard, f, profW + GAP, top, recipeW, rest)
    place(whoCard, f, profW + recipeW + 2 * GAP, top, whoW, rest)
    fitEmpty(recipes, recipeW - 24)
    pick:Width(whoW - 24)
    note:SetWidth(math.max(40, whoW - 24))
    whoH = rest - 46
    stacked = whoW - 24 < 84 + 6 + 96 + 6 + 116
    pageBtn:SetWidth(stacked and math.min(150, whoW - 24 - 84 - 6) or 96)
  end
  f:SetScript("OnSizeChanged", layout)

  -- the numbers and the lists (not redone on every letter typed)
  local function gather()
    books = Professions:Books()
    carriedBy = {}
    local Scrolls = HSQ.RecipeScrolls
    local okS, carried = pcall(function() return Scrolls and Scrolls:List() or {} end)
    if not okS or type(carried) ~= "table" then carried = {} end
    for _, s in ipairs(carried) do carriedBy[s.recipe] = carriedBy[s.recipe] or s end
    privateCount = Professions:PrivateCount()
    local total, nobody = 0, 0
    for _, b in ipairs(books) do
      b.rows = Professions:BookRecipes(b.name)
      b.known = 0
      for _, r in ipairs(b.rows) do
        if r.know > 0 then b.known = b.known + 1 elseif r.total > 0 then nobody = nobody + 1 end
      end
      total = total + #b.rows
    end
    tiles[1]:Set(#books)
    tiles[2]:Set(total)
    tiles[3]:Set(nobody)
    tiles[4]:Set(#carried)
  end

  local function passes(r, q)
    if q ~= "" and not r.lower:find(q, 1, true) then return false end
    if show == "nobody" then return r.total > 0 and r.know == 0 end
    if show == "some" then return r.total > 0 and r.know < r.total end
    if show == "wanted" then return r.wanted > 0 end
    if show == "carried" then return carriedBy[r.id] ~= nil end
    return true
  end

  -- the picked recipe: who knows it, who still needs it, and what is not counted
  showWho = function()
    local e = recipe
    local me, now = HSQ.Members.me, Util.Now()
    member = nil
    local far = face == "ways" and e ~= nil
    -- three buttons do not fit side by side in a narrow card: the third stands above the two
    local up = stacked and not far and 30 or 0
    waysBtn:ClearAllPoints()
    waysBtn:SetPoint("BOTTOMRIGHT", wb, "BOTTOMRIGHT", 0, up)
    whoCard:SetTitle(far and L["Where to get it"] or L["Who knows it"])
    waysBtn:SetText(far and L["Who knows it"] or L["Where to get it"])
    waysBtn:SetEnabled(e ~= nil)
    ways:SetShown(far)
    people:SetShown(not far)
    note:SetShown(not far)
    whisperBtn:SetShown(not far)
    pageBtn:SetShown(not far)
    if not e then
      pick:Set(QUESTION, L["Pick a recipe"], nil, L["Who knows it and who still needs it shows here."], 0)
      people:ClearAllPoints()
      people:SetPoint("TOPLEFT", wb, "TOPLEFT", 0, -60)
      people:SetPoint("BOTTOMRIGHT", wb, "BOTTOMRIGHT", 0, 44)
      people.emptyText = ""
      people:SetData({})
      note:SetText("")
      whisperBtn:SetEnabled(false)
      pageBtn:SetEnabled(false)
      return
    end
    local scroll = carriedBy[e.id]
    local need = (scroll and scroll.need) or Professions:NeedOf(e.id)
    local rows = {}
    local function add(p, knows)
      local class = classOf(p.name)
      local col = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
      local parts = { mark(knows and TICK or CROSS) .. (knows and L["Knows it"] or L["Still needs it"]) }
      if not knows and p.wants then parts[#parts + 1] = L["wants it"] end
      if not knows and p.can == true then parts[#parts + 1] = L["can learn it now"] end
      parts[#parts + 1] = onlineWord(p.name)
      -- an old list says how old it is
      if type(p.t) == "number" and now - p.t > OLD_LIST then
        parts[#parts + 1] = string.format(L["as of %s"], ageText(p.t, now))
      end
      local line = table.concat(parts, DOT)
      local row = {
        who = { name = p.name, knows = knows }, member = p.name,
        setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end,
        title = p.name == me and L["You"] or p.name, color = col and { col.r, col.g, col.b } or nil,
        line = line, right = p.skill and tostring(p.skill) or "",
        tooltip = { title = p.name, body = line .. (p.skill and ("\n" .. L["skill"] .. " " .. tostring(p.skill)) or "") },
        selected = p.name == pickedMember,
        onClick = function() pickedMember = p.name; showWho() end,
      }
      if row.selected then member = row.who end
      rows[#rows + 1] = row
    end
    local knowers, needers = Professions:Knowers(e.id), Professions:Needers(e.id, need)
    for _, p in ipairs(knowers) do add(p, true) end
    for _, p in ipairs(needers) do add(p, false) end
    -- the first who still needs it is picked until another is clicked (the one to hand a scroll to)
    if not member then
      local first = rows[#knowers + 1] or rows[1]
      if first then member, first.selected = first.who, true end
    end

    local total = #knowers + #needers
    local lines = { (prof and prof.name or e.prof or "") .. (total > 0 and (DOT .. knowText(#knowers, total)) or "") }
    if need then lines[#lines + 1] = string.format(L["The scroll asks for skill %d."], need) end
    if scroll then lines[#lines + 1] = scroll.where == "bank" and L["This scroll is in your bank."] or L["You carry this scroll."] end
    local from = not far and HSQ.RecipeSources.Short(e.id)
    if from then lines[#lines + 1] = from end
    pick:Set(recipeIcon(e.id, e.item, prof and prof.name), e.name, nil, lines, 0)
    local nameH = pick.name:GetStringHeight()
    if type(nameH) ~= "number" then nameH = 16 end
    local headH = math.max(32, nameH) + 8
    local factsH = 15 * #lines + 4
    pick.bottom = math.max(0, whoH - headH - factsH)
    pick:Place()

    -- what the count stands on, said once and small
    local said = total > 0 and Util.Plural(total, L["Counted: the 1 guildmate who shared this profession's list."],
      L["Counted: the %d guildmates who shared this profession's list."]) or L["Nobody shared this profession's list yet."]
    if privateCount > 0 then
      said = said .. " " .. Util.Plural(privateCount, L["1 guildmate keeps professions private and is not counted."],
        L["%d guildmates keep professions private and are not counted."])
    end
    note:SetText(said)
    local noteH = note:GetStringHeight()
    if type(noteH) ~= "number" or noteH < 12 then noteH = 40 end
    note:ClearAllPoints()
    note:SetPoint("BOTTOMLEFT", wb, "BOTTOMLEFT", 0, 32 + up)
    ways:ClearAllPoints()
    ways:SetPoint("TOPLEFT", wb, "TOPLEFT", 0, -(headH + factsH + 4))
    ways:SetPoint("BOTTOMRIGHT", wb, "BOTTOMRIGHT", 0, 34)
    if far then showWays(ways, e.id, e.name) end
    people:ClearAllPoints()
    people:SetPoint("TOPLEFT", wb, "TOPLEFT", 0, -(headH + factsH + 4))
    people:SetPoint("BOTTOMRIGHT", wb, "BOTTOMRIGHT", 0, 32 + up + noteH + 16)
    people.emptyText = L["Nobody shared this profession's list yet."]
    people:SetData(rows)
    whisperBtn:SetEnabled(member ~= nil and member.name ~= me)
    pageBtn:SetEnabled(member ~= nil)
  end

  -- auto = the search or the filter changed: a profession without a match hands over to one with
  view = function(auto)
    local q = Util.Trim(search:GetText() or ""):lower()
    local narrowed = q ~= "" or show ~= "all"
    layout()
    profCard:Show()
    recipeCard:SetShown(#books > 0)
    whoCard:SetShown(#books > 0)
    prof = nil
    local firstHit
    for _, b in ipairs(books) do
      b.shown = {}
      for _, r in ipairs(b.rows) do
        if passes(r, q) then b.shown[#b.shown + 1] = r end
      end
      if b.name == pickedProf then prof = b end
      if not firstHit and #b.shown > 0 then firstHit = b end
    end
    if (not prof or (auto and narrowed and #prof.shown == 0)) and firstHit then prof = firstHit end
    prof = prof or books[1]
    pickedProf = prof and prof.name or nil

    local rows = {}
    for _, b in ipairs(books) do
      local line = Util.Plural(b.sharers, L["1 list"], L["%d lists"])
      if narrowed then line = #b.shown == 0 and L["No match"] or Util.Plural(#b.shown, L["1 match"], L["%d matches"]) end
      local cover = b.full and string.format(L["%d of %d recipes"], b.known, #b.rows) or nil
      local tip = Util.Plural(b.sharers, L["1 guildmate shared this profession's list."], L["%d guildmates shared this profession's list."])
      if cover then
        tip = tip .. "\n" .. cover .. "\n" .. L["Recipes at least one guildmate knows, out of all the game lists for this profession."]
      else
        tip = tip .. "\n" .. L["Not the game's whole list yet. It comes when you or a guildmate with this version of Hearthsquare opens this profession's window."]
      end
      rows[#rows + 1] = {
        icon = profIcon(b.name), title = b.name, line = line, cover = cover, known = b.known, total = b.full and #b.rows or 0,
        tip = tip, selected = b == prof,
        onClick = function() pickedProf, pickedRecipe, pickedMember = b.name, nil, nil; view() end,
      }
    end
    profList:SetData(rows)

    recipe = nil
    local list = {}
    for _, r in ipairs(prof and prof.shown or {}) do
      local scroll = carriedBy[r.id]
      local line = knowText(r.know, r.total) or L["Nobody shared this profession's list yet."]
      local body = { line }
      if r.wanted > 0 then body[#body + 1] = Util.Plural(r.wanted, L["1 guildmate marked it as wanted."], L["%d guildmates marked it as wanted."]) end
      if scroll then body[#body + 1] = scroll.where == "bank" and L["This scroll is in your bank."] or L["You carry this scroll."] end
      local row = {
        recipe = r, setIcon = lazyIcon(r.id, r.item, prof.name), title = r.name, line = line,
        right = (scroll and BAG_MARK or "") .. (r.wanted > 0 and starMark() or ""),
        tooltip = { title = r.name, body = table.concat(body, "\n") },
        selected = r.id == pickedRecipe,
        onClick = function() pickedRecipe, pickedMember = r.id, nil; view() end,
      }
      if row.selected then recipe = r end
      list[#list + 1] = row
    end
    if not recipe and list[1] then recipe, list[1].selected = list[1].recipe, true end
    pickedRecipe = recipe and recipe.id or nil
    recipes.emptyText = (show == "carried" and L["You carry no recipe scroll of this profession that a guildmate needs. Your bank counts as it was when you last stood at it."])
      or (show == "wanted" and L["Nobody marked a recipe of this profession as wanted."])
      or (show == "nobody" and q == "" and L["At least one guildmate knows every recipe of this profession."])
      or (show == "some" and q == "" and L["Everybody who shared this profession knows every recipe of it."])
      or L["No recipe matches."]
    recipes:SetData(list)
    fitEmpty(recipes)
    showWho()
  end

  function f:Refresh()
    gather()
    -- another tab asked for one recipe: it is shown, whatever was searched before
    local want = ctx.bookPick
    ctx.bookPick = nil
    if want then
      for _, b in ipairs(books) do
        for _, r in ipairs(b.rows) do
          if r.id == want then
            pickedProf, pickedRecipe, pickedMember, show = b.name, r.id, nil, "all"
            showBtn:SetValue("all")
            search:SetText("")
          end
        end
      end
    end
    view()
  end
  f:SetScript("OnShow", function() Professions:AskGuild(false) end)
end

---------------------------------------------------------------------------
-- My professions (a card each), and beside them my recipes: the game's whole
-- list for one of my professions, each known or not, with how the guild
-- stands with it. A recipe I do not know can be marked as wanted.
---------------------------------------------------------------------------
local PROF_MIN, PROF_MAX = 120, 240
local PROF_HEAD, PROF_LINE = 88, 13 -- a profession card without its lines of text, and one such line
local FORGET_H = 24                 -- room the "Forget" button takes at the foot of a card
local MINE_FILTERS = { { value = "all", label = "All recipes" }, { value = "known", label = "I know" },
  { value = "unknown", label = "I do not know" }, { value = "nobody", label = "Nobody in the guild knows" },
  { value = "wanted", label = "Marked as wanted" }, { value = "trainer", label = "From a trainer" }, { value = "vendor", label = "From a vendor" },
  { value = "drop", label = "From drops" }, { value = "quest", label = "From quests" } }
local WAYS = { trainer = true, vendor = true, drop = true, quest = true } -- (the choices that ask where a recipe comes from)

local function mineTab(f, ctx)
  local mine = {}      -- Professions:Mine() (set by Refresh)
  local sharing = true
  local prof           -- the profession whose recipes are listed
  local show = "all"
  local all = {}       -- that profession's recipes (Professions:MyRecipes)
  local picked, recipe -- the clicked recipe, and the row it points at right now
  local showList

  local tiles = {
    W.StatTile(f, icon("hammer", "Trade_BlackSmithing"), L["My professions"]),
    W.StatTile(f, icon("scroll", "INV_Scroll_03"), L["Recipes I know"]),
    W.StatTile(f, icon("hourglass", "INV_Misc_PocketWatch_01"), L["Cooldowns ready"]),
    W.StatTile(f, icon("search", "INV_Misc_Spyglass_03"), L["Recipes I do not know"]),
  }

  HSQ.Help:Anchor("artisans.mine.tiles", tiles[1], tiles[4])

  -- shown instead of the cards until a profession is known
  local none = W.Card(f, L["My professions"])
  local noneText = wrapped(none.body, "GameFontHighlight")
  noneText:SetPoint("TOPLEFT", 0, 0)
  noneText:SetPoint("RIGHT", none.body, "RIGHT", 0, 0)
  noneText:SetText(L["Open each of your profession windows once, and Hearthsquare remembers them (and shares them with the guild if your privacy settings allow)."])

  local scroll = quietScroll(f)
  HSQ.Help:Anchor("artisans.mine.cards", scroll)
  local cards = {}
  -- How many lines of text a profession's card holds (the same lines Refresh writes).
  local function profLines(p)
    local lines = 0
    if p.recipes then
      local cds = type(p.cds) == "table" and #p.cds or 0
      if cds > 0 then lines = 1 + cds end
      if p.t then lines = lines + 1 end
    else
      lines = 2 -- the hint to open the profession's window folds onto a second line
    end
    if not sharing then lines = lines + 1 end
    return lines
  end

  local function profCard(i)
    local c = cards[i]
    if c then return c end
    c = W.Card(scroll.child, " ")
    c.count = W.Text(c, "", "GameFontDisableSmall", "RIGHT")
    c.count:SetPoint("TOPRIGHT", c, "TOPRIGHT", -14, -16)
    c.title:SetPoint("RIGHT", c.count, "LEFT", -6, 0)
    c.title:SetWordWrap(false)
    c.icon = c.body:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(32, 32)
    c.icon:SetPoint("TOPLEFT", 0, 0)
    c.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    c.meter = W.Meter(c.body, 140, 18)
    c.meter:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 8, -7)
    c.meter:SetPoint("RIGHT", c.body, "RIGHT", 0, 0)
    c.text = wrapped(c.body)
    c.text:SetPoint("TOPLEFT", c.body, "TOPLEFT", 0, -40)
    c.text:SetPoint("BOTTOMRIGHT", c.body, "BOTTOMRIGHT", 0, 0)
    -- a saved profession can be forgotten: one I dropped, or a list that was never mine
    c.forget = W.Button(c.body, L["Forget"], 78, function()
      local name = c.prof
      if not name then return end
      W.Confirm("HSQ_PROFFORGET", string.format(L["Forget %s? Hearthsquare drops its saved list of this profession and tells the guild. Your recipes in the game are not touched: opening the profession's window reads them again."], name),
        function() Professions:ForgetMine(name) end)
    end, "quiet")
    c.forget:SetPoint("BOTTOMRIGHT", c.body, "BOTTOMRIGHT", 0, 0)
    W.AttachHelp(c.forget, L["Forget"], L["For a profession you dropped, or a list here that is not yours. Your recipes in the game are not touched."])
    -- everything on hover, for cards too small to show it
    c:EnableMouse(true)
    c:SetScript("OnEnter", function(self)
      if not self.tipTitle then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.tipTitle, 1, 0.82, 0)
      if self.tipBody and self.tipBody ~= "" then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cards[i] = c
    return c
  end

  -- my recipes
  local recipeCard = W.Card(f, L["My recipes"])
  HSQ.Help:Anchor("artisans.mine.recipes", recipeCard)
  local mb = recipeCard.body
  local profBtn = W.Cycle(mb, 150, { { value = "", label = "Pick a profession" } }, function(v) prof = v; picked = nil; f:Refresh() end)
  profBtn:SetPoint("TOPLEFT", 0, -16)
  W.Label(mb, L["Profession"], profBtn)
  local showBtn = W.Cycle(mb, 150, MINE_FILTERS, function(v) show = v; showList() end)
  W.Label(mb, L["Show"], showBtn)
  local search = W.SearchBox(mb, 160, L["Search my recipes"], function() showList() end)
  search:SetPoint("TOPLEFT", 0, -46)
  search:SetPoint("RIGHT", mb, "RIGHT", 0, 0)
  local list = W.RichList(mb, 36)
  list.rightWidth = 18
  fill(list, mb, 44, 76)
  -- where to get the picked recipe, under the list
  local waysHead = W.Text(mb, L["Where to get it"], "GameFontNormal")
  local ways = wayList(mb)
  local wishBtn = W.Button(mb, L["Mark as wanted"], 170, function()
    if not recipe or recipe.known then return end
    local ok, why = Professions:SetWish(recipe.id, not recipe.wants)
    if not ok and why then HSQ:Print(why) end
  end, "stone")
  wishBtn:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(wishBtn, L["Mark as wanted"], L["Guildmates who find this recipe see you first under \"Still needs it\". Nothing is announced."])
  local whoBtn = W.Button(mb, L["Who knows it"], 120, function()
    if recipe and ctx and ctx.book then ctx.book(recipe.id) end
  end, "quiet")
  whoBtn:SetPoint("LEFT", wishBtn, "RIGHT", 6, 0)
  W.AttachHelp(whoBtn, L["Who knows it"], L["Opens the Recipe book at this recipe."])

  -- for the tests: the parts by name
  f.parts = { tiles = tiles, profession = profBtn, filter = showBtn, search = search, recipes = list, wish = wishBtn, who = whoBtn, cards = cards, ways = ways }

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
    local leftW = math.floor((w - GAP) * 0.46)
    local rightW = w - leftW - GAP
    place(recipeCard, f, leftW + GAP, top, rightW, rest)
    -- the two choices share the card's width
    local half = math.max(100, math.min(200, math.floor((rightW - 24 - 6) / 2)))
    profBtn:SetWidth(half)
    showBtn:SetWidth(half)
    showBtn:ClearAllPoints()
    showBtn:SetPoint("TOPLEFT", mb, "TOPLEFT", half + 6, -16)
    fitEmpty(list, rightW - 24)
    -- the list keeps at least three rows; what is left over shows where to get the picked one
    local room = rest - 46 - 76 - 44
    local rows = math.max(1, math.min(5, math.floor((room * 0.45 - 22) / 36)))
    fill(list, mb, 44 + rows * 36 + 24, 76)
    waysHead:ClearAllPoints()
    waysHead:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 38 + rows * 36 + 2)
    ways:ClearAllPoints()
    ways:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 36)
    ways:SetPoint("RIGHT", mb, "RIGHT", 0, 0)
    ways:SetHeight(rows * 36)
    place(none, f, 0, top, leftW, rest)
    -- a card for each profession: they share the height, and scroll when they can't fit.
    -- A card with more lines than that height holds (a profession with two cooldowns has
    -- four) is as much taller as its lines need, so none of them ends in "...".
    local n = #mine
    local ch = math.max(PROF_MIN, math.min(PROF_MAX, math.floor((rest - GAP * math.max(0, n - 1)) / math.max(1, n))))
    local heights, total = {}, math.max(0, n - 1) * GAP
    for i = 1, n do
      heights[i] = math.max(ch, PROF_HEAD + profLines(mine[i]) * PROF_LINE + (mine[i].recipes and FORGET_H or 0))
      total = total + heights[i]
    end
    local sw = total > rest and (leftW - BAR) or leftW
    place(scroll, f, 0, top, sw, rest)
    scroll.child:SetHeight(math.max(10, total))
    local y = 0
    for i = 1, n do
      place(profCard(i), scroll.child, 0, y, sw, heights[i])
      y = y + heights[i] + GAP
    end
  end
  f:SetScript("OnSizeChanged", layout)

  -- the picked profession's recipes, the ones the choice and the search let through
  showList = function()
    local q = Util.Trim(search:GetText() or ""):lower()
    local star = starMark()
    recipe = nil
    local rows = {}
    for _, r in ipairs(all) do
      local s = Professions:Standing(r.id)
      local know, total = s and #s.know or 0, s and s.total or 0
      local pass = (q == "" or r.lower:find(q, 1, true) ~= nil)
        and (show == "all" or (show == "known" and r.known) or (show == "unknown" and not r.known)
          or (show == "nobody" and not r.known and total > 0 and know == 0) or (show == "wanted" and r.wants)
          or (WAYS[show] and HSQ.RecipeSources.Has(r.id, show)))
      if pass then
        local guild
        if total > 0 then
          guild = know == 0 and L["nobody in the guild knows it yet"] or string.format(L["%d of %d in the guild know it"], know, total)
        end
        -- one I do not know says where to get it; how the guild stands with it is on the hover
        local from = not r.known and HSQ.RecipeSources.Short(r.id) or nil
        local line = mark(r.known and TICK or CROSS) .. (r.known and L["You know it"] or from or L["Not learned"]) .. (guild and not from and (DOT .. guild) or "")
        local body = (r.known and L["You know it"] or L["Not learned"]) .. (guild and ("\n" .. guild) or "")
        if r.wants then body = body .. "\n" .. L["You marked it as wanted."] end
        if from then body = body .. "\n\n" .. L["Where to get it"] .. ":\n" .. HSQ.RecipeSources.Text(r.id, 4) end
        local row = {
          recipe = r, setIcon = lazyIcon(r.id, r.item, prof), title = r.name, line = line, right = r.wants and star or "",
          tooltip = { title = r.name, body = body }, selected = r.id == picked,
          onClick = function() picked = r.id; showList() end,
        }
        if row.selected then recipe = r end
        rows[#rows + 1] = row
      end
    end
    if not recipe and rows[1] then recipe, rows[1].selected = rows[1].recipe, true end
    if #all == 0 then
      list.emptyText = L["Open a profession window once so Hearthsquare learns its full recipe list."]
    elseif show == "nobody" and q == "" then
      list.emptyText = L["At least one guildmate knows every recipe of this profession."]
    elseif show == "unknown" and q == "" then
      list.emptyText = L["You know every recipe the game lists for this profession."]
    elseif show == "wanted" and q == "" then
      list.emptyText = L["You marked no recipe as wanted. Pick one you do not know and press \"Mark as wanted\"."]
    elseif WAYS[show] and not HSQ.RecipeSources.Ready() then
      list.emptyText = L["The Hearthsquare Loot Data add-on knows where recipes come from. It is not switched on."]
    else
      list.emptyText = L["No recipe matches."]
    end
    list:SetData(rows)
    fitEmpty(list)
    wishBtn:SetText(recipe and recipe.wants and L["No longer wanted"] or L["Mark as wanted"])
    wishBtn:SetEnabledWhy(recipe ~= nil and not recipe.known, recipe and L["You know this recipe already."] or nil)
    whoBtn:SetEnabled(recipe ~= nil)
    local skill = recipe and HSQ.RecipeSources.Skill(recipe.id)
    waysHead:SetText(L["Where to get it"] .. (skill and (DOT .. string.format(L["Skill %d"], skill)) or ""))
    waysHead:SetShown(recipe ~= nil)
    ways:SetShown(recipe ~= nil)
    showWays(ways, recipe and recipe.id, recipe and recipe.name)
  end

  function f:Refresh()
    local now = Util.Now()
    mine = Professions:Mine()
    sharing = HSQ.Privacy:Allows("professions") and true or false
    layout()
    none:SetShown(#mine == 0)
    scroll:SetShown(#mine > 0)

    local known, ready, unknown = 0, 0, 0
    local options = {}
    for i, p in ipairs(mine) do
      local c = profCard(i)
      c.prof = p.name
      c:SetTitle(p.name)
      c.icon:SetTexture(profIcon(p.name))
      local skill, max = tonumber(p.skill) or 0, tonumber(p.max) or 300
      c.meter:Set(max > 0 and skill / max or 0, string.format(L["%d of %d"], skill, max), skill >= max)
      local lines = {}
      local full
      if p.recipes then
        known = known + p.recipes
        full = Professions:MyRecipes(p.name)
        local n = full and #full or 0
        unknown = unknown + math.max(0, n - p.recipes)
        options[#options + 1] = { value = p.name, label = p.name }
        if #p.cds > 0 then lines[#lines + 1] = Theme:PageHex("heading") .. L["Cooldowns"] .. "|r" end
        -- recipes that share one timer (the Transmutes) are one line, as on the Cooldowns tab
        local mineCds = {}
        for _, cd in ipairs(p.cds) do mineCds[#mineCds + 1] = { name = "", prof = p.name, recipe = cd.name, ready = cd.ready } end
        for _, grp in ipairs(Professions.GroupCooldowns(mineCds)) do
          local when, isReady = readyText(grp.cd.ready, now)
          if isReady then ready = ready + 1 end
          local more = #grp.recipes - 1
          local what = more > 0 and string.format(L["%s and %d more"], grp.cd.recipe, more) or grp.cd.recipe
          lines[#lines + 1] = what .. ": " .. when
        end
        if p.t then lines[#lines + 1] = string.format(L["as of %s"], date("%d %b %H:%M", p.t)) end
        -- "Recipes: 50 of 196" once the game's whole list is here
        c.count:SetText(n > p.recipes and string.format(L["Recipes: %d of %d"], p.recipes, n) or string.format(L["Recipes: %d"], p.recipes))
      else
        c.count:SetText("")
        lines[1] = L["Open this profession's window once, and Hearthsquare learns your recipes."]
      end
      if not sharing then lines[#lines + 1] = L["Not shared with the guild (your Privacy settings)."] end
      local body = table.concat(lines, "\n")
      c.text:SetText(body)
      c.text:ClearAllPoints()
      c.text:SetPoint("TOPLEFT", c.body, "TOPLEFT", 0, -40)
      c.text:SetPoint("BOTTOMRIGHT", c.body, "BOTTOMRIGHT", 0, p.recipes and FORGET_H or 0)
      c.forget:SetShown(p.recipes ~= nil)
      c.tipTitle, c.tipBody = p.name, body
      c:Show()
    end
    for i = #mine + 1, #cards do cards[i]:Hide() end

    -- my recipes, for the picked profession (the first of mine to start with)
    local has = false
    for _, o in ipairs(options) do if o.value == prof then has = true end end
    if #options > 0 then
      profBtn:SetOptions(options)
      if not has then prof, picked = options[1].value, nil end
      profBtn:SetValue(prof)
    else
      prof = nil
    end
    all = prof and Professions:MyRecipes(prof) or {}
    showList()

    tiles[1]:Set(#mine)
    tiles[2]:Set(known)
    tiles[3]:Set(ready)
    tiles[4]:Set(unknown)
  end
end

---------------------------------------------------------------------------
-- The section
---------------------------------------------------------------------------
local TABS = { { key = "who", label = "Find a crafter" }, { key = "orders", label = "Crafting orders" },
  { key = "upgrades", label = "Upgrades for me" }, { key = "cooldowns", label = "Cooldowns" },
  { key = "book", label = "Recipe book", help = "Every recipe of a profession: who in the guild knows it and who still needs it." },
  { key = "mine", label = "My professions" } }

local function build(body)
  -- what the tabs hand each other: ctx.order(text) opens the order form with the
  -- text filled in, ctx.show(id) opens the orders with that one picked
  local ctx = {}
  local function nav(key) if body.tabs then body.tabs:Select(key) end end
  function ctx.order(text) ctx.prefill = text; nav("orders") end
  function ctx.show(id) ctx.showOrder = id; nav("orders") end
  -- ctx.book(recipe) opens the Recipe book at that recipe
  function ctx.book(id) ctx.bookPick = id; nav("book") end
  local builders = {
    who = function(f) whoTab(f, ctx) end, orders = function(f) ordersTab(f, ctx) end,
    upgrades = function(f) upgradesTab(f, ctx) end, cooldowns = function(f) cooldownsTab(f, ctx) end,
    book = function(f) bookTab(f, ctx) end, mine = function(f) mineTab(f, ctx) end,
  }
  W.TabbedSection(body, TABS, builders, { "PROFESSIONS_UPDATED", "LEDGER_CHANGED", "RECIPE_SCROLLS" })
  -- who is online changes with the roster; item names and pictures arrive from
  -- the game a moment after they're first asked for
  local function again() if body:IsVisible() then body.Refresh() end end
  HSQ:On("ROSTER_UPDATED", again)
  HSQ:On("ATLAS_NAMES", again)
end

MainWindow:RegisterSection({
  id = "artisans", order = 90, icon = "Interface\\Icons\\Trade_BlackSmithing",
  label = "Artisan's Row", line = "Who crafts what, crafting orders, cooldowns and upgrades",
  build = build,
  onShow = function(body) body.Refresh() end,
})
