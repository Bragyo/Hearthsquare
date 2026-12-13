-- The Loot Atlas window: browse every dungeon and raid, its bosses and their
-- loot with pictures, search everything at once, and build your own loot lists.
--   * Each item is shown once. Tabs split a place's loot into gear, recipes and
--     the rest; an item that several bosses drop says so.
--   * "My loot lists" (top of the left column) turns the window into the editor
--     for your Wishlist and your own lists (World/Lists.lua).
--   HSQ.LootBrowser:Open()                         browse
--   HSQ.LootBrowser:Open({ lists = true, list = key })   straight to a loot list
--   HSQ.LootBrowser:Open({ title, pickLabel, onPick = function(id, link) end })
local _, HSQ = ...
local LootBrowser = {}
HSQ.LootBrowser = LootBrowser
local W, L, Atlas = HSQ.Widgets, HSQ.L, HSQ.Atlas

local INST_ROW_H, BOSS_ROW_H, ITEM_ROW_H = 46, 30, 42
local LEFT_W, MID_W = 262, 200
local RIGHT_TEXT_W = 150       -- the "where it drops" column of an item row
local CHANCE_W = 58            -- the drop chance column at its right ("40%", "up to 2%")
local QUEST_LIST_W = 300       -- the quest list of the Quests tab; the chosen quest shows at its right
local LIST_TOOLS_H = 116       -- the list buttons under the middle column
local TIP_SOURCES = 8          -- bosses named in a tooltip before "and N more"
local STRIP_H = 68             -- the dark strip under the place's name on its painting
local INST_NAME_W = 170        -- room for a place's name in the left list
local FACTS_MAX, FACT_LABEL_W, BANNER_H = 5, 84, 118
LootBrowser.ALL_ICON = "Interface\\Icons\\INV_Misc_Book_09"
LootBrowser.LISTS_ICON = "Interface\\Icons\\INV_Misc_Note_01"
LootBrowser.LISTS = "*lists*"  -- the "My loot lists" entry in the left column
LootBrowser.NEW_LIST = "*new*" -- the "New list..." choice in the "Add to" picker
LootBrowser.WORLD = "*world*"  -- the open world: a zone (state.zone) and its rares and vendors

-- The tabs above the item list: what kind of thing an item is.
LootBrowser.TABS = {
  { key = "gear", label = "Gear" }, { key = "recipe", label = "Recipes" },
  { key = "other", label = "Other" }, { key = "all", label = "Everything" },
  -- not loot: the place's quests and who in the guild is on them (only when a place is open)
  { key = "quests", label = "Quests" },
}

-- " (level 17-26)" for a dungeon or raid with known levels
function LootBrowser.LevelText(inst)
  if not inst or not inst.min or inst.min == 0 then return "" end
  if not inst.max or inst.max == 0 or inst.max == inst.min then return " " .. string.format(L["(level %d)"], inst.min) end
  return " " .. string.format(L["(level %d-%d)"], inst.min, inst.max)
end

-- "22% chance" / "3.4% chance" / "<1% chance"
function LootBrowser.ChanceText(p)
  if type(p) ~= "number" then return "" end
  if p < 1 then return string.format(L["%s%% chance"], "<1") end
  return string.format(L["%s%% chance"], (p >= 10 or p == math.floor(p)) and tostring(math.floor(p + 0.5)) or string.format("%.1f", p))
end

---------------------------------------------------------------------------
-- small helpers
---------------------------------------------------------------------------
local function qualityColor(q)
  if q and C_Item and C_Item.GetItemQualityColor then
    local ok, r, g, b = pcall(C_Item.GetItemQualityColor, q)
    if ok and type(r) == "number" then return r, g, b end
  end
  return 1, 1, 1
end

local function linkFor(id)
  return HSQ.Items.Link(id) -- also asks the game to load the item when it has not
end

-- "Head, Plate" style description of an item
local function kindText(id)
  local f = Atlas.Facts(id)
  local parts = {}
  local loc = f.loc
  if loc and loc ~= "" and loc ~= "INVTYPE_NON_EQUIP_IGNORE" and type(_G[loc]) == "string" then parts[#parts + 1] = _G[loc] end
  -- the kind: the word the game gave with the item itself, else the name of its class and subclass
  -- (armor is "Cloth", "Leather", "Mail" or "Plate")
  local sub = f.subType
  if not sub and f.classID and C_Item and C_Item.GetItemSubClassInfo then
    local ok, got = pcall(C_Item.GetItemSubClassInfo, f.classID, f.subclassID or 0)
    if ok then sub = got end
  end
  if type(sub) == "string" and sub ~= "" and sub ~= parts[1] then parts[#parts + 1] = sub end
  return table.concat(parts, ", ")
end

local function bossName(b) return b.name == Atlas.OTHER and L["Other drops"] or (b.label or b.name) end

-- "1 item" / "7 items"
local function itemCount(n) return n == 1 and L["1 item"] or HSQ.Util.Plural(n, L["1 item"], L["%d items"]) end
LootBrowser.ItemCount = itemCount

-- The line under a place's name: "Dungeon (level 17-26): 8 bosses, 21 items", or
-- for a new Forever dungeon nobody here has looted in yet, where it is.
function LootBrowser.PlaceLine(inst)
  local kind = (inst.raid and L["Raid"] or L["Dungeon"]) .. LootBrowser.LevelText(inst)
  if inst.count == 0 and inst.forever then
    return kind .. ": " .. L["new in Forever"] .. (inst.zone and (", " .. inst.zone) or "")
  end
  return kind .. ": " .. HSQ.Util.Plural(#inst.bosses, L["1 boss"], L["%d bosses"]) .. ", " .. itemCount(inst.count)
end

-- The short second line of a place in the left list: "Level 13 to 22, 4 bosses".
-- A place with no bosses yet leaves them out; a new Forever dungeon says so.
function LootBrowser.ShortLine(inst)
  local parts = {}
  if inst.min and inst.min > 0 then
    if inst.max and inst.max > inst.min then parts[1] = string.format(L["Level %d to %d"], inst.min, inst.max)
    else parts[1] = string.format(L["Level %d"], inst.min) end
  end
  if #inst.bosses > 0 then parts[#parts + 1] = HSQ.Util.Plural(#inst.bosses, L["1 boss"], L["%d bosses"])
  elseif inst.forever and inst.count == 0 then parts[#parts + 1] = L["new in Forever"] end
  return table.concat(parts, ", ")
end

-- The guild's runs of a place from its raid records: how many raid nights were held
-- there, and the newest boss kill ({ t, boss }, or nil).
function LootBrowser.GuildRuns(inst)
  local R = HSQ.Raids
  if not (inst and R and R.Index) then return 0, nil end
  local ok, all = pcall(R.Index, R)
  if not ok or type(all) ~= "table" then return 0, nil end
  local keys = {}
  for _, n in ipairs({ inst.name, inst.localName }) do
    local k = Atlas.PlaceKey(n)
    if k then keys[k] = true end
  end
  local runs, last = 0, nil
  for _, r in pairs(all) do
    local zone = r.start and Atlas.PlaceKey(r.zone)
    if zone and keys[zone] then
      runs = runs + 1
      for _, b in ipairs(r.bosses or {}) do
        if type(b.t) == "number" and (not last or b.t > last.t) then last = { t = b.t, boss = b.name } end
      end
    end
  end
  return runs, last
end

-- What the Atlas knows about a place, as { label, value } lines for the middle
-- column. A fact there is no data for is left out, never shown empty.
function LootBrowser.PlaceFacts(inst)
  local out = {}
  if not inst then return out end
  local function add(label, value) if value ~= nil and value ~= "" then out[#out + 1] = { label = label, value = value } end end
  if inst.world then
    -- a zone of the open world: the levels of its rares, how many rares and vendors
    if inst.min then add(L["Level"], (inst.max and inst.max > inst.min) and string.format(L["%d to %d"], inst.min, inst.max) or tostring(inst.min)) end
    if #inst.rares > 0 then add(L["Rare spawns"], tostring(#inst.rares)) end
    if #inst.vendors > 0 then add(L["Vendors"], tostring(#inst.vendors)) end
    return out
  end
  if inst.min and inst.min > 0 then
    add(L["Level"], (inst.max and inst.max > inst.min) and string.format(L["%d to %d"], inst.min, inst.max) or tostring(inst.min))
  end
  if type(inst.zone) == "string" and inst.zone ~= "" then add(L["Zone"], inst.zone) end
  if #inst.bosses > 0 then add(L["Bosses"], tostring(#inst.bosses)) end
  local runs, last = LootBrowser.GuildRuns(inst)
  if runs > 0 then add(L["Guild runs"], tostring(runs)) end
  if last then add(L["Last guild kill"], ((type(last.boss) == "string" and last.boss ~= "") and (last.boss .. ", ") or "") .. date("%d %b", last.t)) end
  return out
end

-- The border round an item's picture: the game's quality colour, a dim bronze
-- while the item's quality is not known yet.
function LootBrowser.BorderColor(q)
  if type(q) ~= "number" then return 0.45, 0.36, 0.2 end -- fixed color: dim bronze, an item border of unknown quality
  return qualityColor(q)
end

-- "Hamhock, Bazil Thredd +2": the other bosses that drop an item
function LootBrowser.AlsoText(d)
  local names, more = {}, 0
  for _, b in ipairs(d.bosses or {}) do
    if b.name ~= d.boss then
      if #names < 2 then names[#names + 1] = bossName(b) else more = more + 1 end
    end
  end
  if #names == 0 then return "" end
  return string.format(L["Also: %s"], table.concat(names, ", ") .. (more > 0 and (" +" .. more) or ""))
end

-- The "where it drops" text of an item row. view = "place" (a whole dungeon),
-- "boss" (one boss), "wide" (search, every item) or "list" (one of my lists).
function LootBrowser.WhereText(d, view)
  if view == "list" then return Atlas:DropText(d.id, true) or "" end
  if not d.inst and type(d.world) == "table" then return LootBrowser.WorldWhere(d.world) end
  if not d.inst then return L["not seen in a dungeon yet"] end
  if view == "wide" then
    local more = (d.places or 1) - 1
    return Atlas:DisplayName(d.inst) .. (more > 0 and (" " .. string.format(L["(+%d more)"], more)) or "")
  end
  local chance = d.chance and LootBrowser.ChanceText(d.chance) or ""
  if view == "boss" then return chance end
  if (d.n or 1) > 1 then
    return string.format(L["%d bosses"], d.n) .. (chance ~= "" and (", " .. string.format(L["up to %s"], chance)) or "")
  end
  local boss = (d.boss and d.boss ~= Atlas.OTHER and d.boss ~= Atlas.UNLISTED) and (d.bossLabel or d.boss) or ""
  return boss .. ((boss ~= "" and chance ~= "") and ", " or "") .. chance
end

-- The same in two parts for an item row: where it drops, and the drop chance
-- on its own ("40%", "up to 2%", "<1%"; "" when not known) for the column at
-- the right, so it is never cut.
function LootBrowser.ChanceShort(p)
  if type(p) ~= "number" then return "" end
  if p < 1 then return "<1%" end
  return ((p >= 10 or p == math.floor(p)) and tostring(math.floor(p + 0.5)) or string.format("%.1f", p)) .. "%"
end

-- Where an open-world item comes from, short: "Elwynn Forest" or the source's name.
function LootBrowser.WorldWhere(s)
  if type(s) ~= "table" then return "" end
  return s.map and Atlas.ZoneName(s.map) or s.name or ""
end

-- "1g 5s 36c" for a vendor's price ("" when not known)
function LootBrowser.PriceText(copper)
  if type(copper) ~= "number" or copper <= 0 then return "" end
  local g, s, c = math.floor(copper / 10000), math.floor((copper % 10000) / 100), copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if c > 0 and g == 0 then parts[#parts + 1] = c .. "c" end -- (copper left out beside gold: the column is narrow)
  return table.concat(parts, " ")
end

function LootBrowser.WhereParts(d, view)
  if view == "zone" and d.world == true then
    -- a zone's rares and vendors: the source (when all are shown), and the chance or the price
    local right = d.price and LootBrowser.PriceText(d.price) or (d.chance and LootBrowser.ChanceShort(d.chance) or "")
    if LootBrowser.state and LootBrowser.state.boss then return d.from or "", right end
    return d.from or d.bossLabel or "", right
  end
  if view == "list" or view == "wide" or not d.inst then return LootBrowser.WhereText(d, view), "" end
  local chance = d.chance and LootBrowser.ChanceShort(d.chance) or ""
  if view == "boss" then return "", chance end
  if (d.n or 1) > 1 then
    return string.format(L["%d bosses"], d.n), chance ~= "" and string.format(L["up to %s"], chance) or ""
  end
  -- ("Other drops" and the "Listed by the game" entry name no boss: their heading says what they are)
  local boss = (d.boss and d.boss ~= Atlas.OTHER and d.boss ~= Atlas.UNLISTED) and (d.bossLabel or d.boss) or ""
  return boss, chance
end

-- Put a heading row in front of each group of rows. Rows must already be sorted
-- so that a group's rows sit together. One group gets no heading unless always.
function LootBrowser.Grouped(rows, keyOf, titleOf, always)
  local out, groups, order = {}, {}, {}
  for _, r in ipairs(rows) do
    local k = keyOf(r)
    if not groups[k] then groups[k] = {}; order[#order + 1] = k end
    groups[k][#groups[k] + 1] = r
  end
  if #order < 2 and not (always and #order == 1) then return rows end
  for _, k in ipairs(order) do
    out[#out + 1] = { header = titleOf(k, groups[k][1]), count = #groups[k] }
    for _, r in ipairs(groups[k]) do out[#out + 1] = r end
  end
  return out
end

local function panelBg(frame, a)
  local t = frame:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints()
  t:SetColorTexture(HSQ.Skin:Role("panel", a or 0.85))
  local edge = frame:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPLEFT"); edge:SetPoint("TOPRIGHT"); edge:SetHeight(1)
  edge:SetColorTexture(HSQ.Theme:Color("trim"))
  local edge2 = frame:CreateTexture(nil, "BORDER")
  edge2:SetPoint("BOTTOMLEFT"); edge2:SetPoint("BOTTOMRIGHT"); edge2:SetHeight(1)
  edge2:SetColorTexture(HSQ.Theme:Color("trim"))
  HSQ.Util.Crisp(edge); HSQ.Util.Crisp(edge2)
  return t
end

-- A scrolling column of reusable rows. make(row) builds one row, fill(row, data) shows data on it.
local function rowList(parent, rowH, make, fill)
  local list = CreateFrame("Frame", nil, parent)
  list.rows, list.data, list.offset = {}, {}, 0
  local function count()
    local h = list:GetHeight()
    return math.max(1, math.floor((type(h) == "number" and h or rowH) / rowH))
  end
  function list:Refresh()
    local n = count()
    self.offset = math.max(0, math.min(self.offset, #self.data - n))
    -- the kit's scroll bar at the right while rows are hidden (rows make room for it)
    local maxOffset = math.max(0, #self.data - n)
    self.bar:SetRange(maxOffset, self.offset, n)
    for i = 1, n do
      local r = self.rows[i]
      if not r then
        r = CreateFrame("Button", nil, self)
        r:SetHeight(rowH)
        r:SetPoint("TOPLEFT", 0, -(i - 1) * rowH)
        r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local hl = r:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.10))
        r.sel = r:CreateTexture(nil, "BACKGROUND", nil, 1)
        r.sel:SetAllPoints(); r.sel:SetColorTexture(HSQ.Skin:Role("highlight", 0.18))
        make(r)
        self.rows[i] = r
      end
      r:SetPoint("RIGHT", self, "RIGHT", maxOffset > 0 and -14 or 0, 0)
      local d = self.data[self.offset + i]
      r.data = d
      if d then fill(r, d); r:Show() else r:Hide() end
    end
    for i = n + 1, #self.rows do self.rows[i]:Hide() end
    if self.onRefresh then self.onRefresh(self, n) end
  end
  function list:SetData(rows, keepOffset)
    self.data = rows or {}
    if not keepOffset then self.offset = 0 end
    self:Refresh()
  end
  list.bar = W.ScrollBar(list, function(v) list.offset = math.floor(v + 0.5); list:Refresh() end)
  list.bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", -2, -2)
  list.bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", -2, 2)
  list:EnableMouseWheel(true)
  list:SetScript("OnMouseWheel", function(self, delta) self.offset = math.max(0, self.offset - delta * 3); self:Refresh() end)
  list:SetScript("OnSizeChanged", function(self) self:Refresh() end)
  return list
end

-- A button as wide as its words (measured by the game; counted in letters as a fallback).
local function fitWidth(b, text, min, pad)
  local fs = b.GetFontString and b:GetFontString()
  local w = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(w) ~= "number" or w <= 0 then w = HSQ.Util.Chars(text) * 7 end
  w = math.max(min or 70, math.floor(w + (pad or 24)))
  b:SetWidth(w)
  return w
end

---------------------------------------------------------------------------
-- the window
---------------------------------------------------------------------------
function LootBrowser:Build()
  local Skin = HSQ.Skin
  local skinned = Skin and Skin:Enabled()
  local f, parts
  if skinned then
    f = CreateFrame("Frame", "HearthsquareLootAtlas", UIParent)
    parts = Skin:Window(f, { title = L["Loot Atlas"], logo = "chest", help = "atlas" })
    self.parts = parts
  else
    f = CreateFrame("Frame", "HearthsquareLootAtlas", UIParent, "ButtonFrameTemplate")
    if _G.ButtonFrameTemplate_HideButtonBar then pcall(_G.ButtonFrameTemplate_HideButtonBar, f) end
    if _G.ButtonFrameTemplate_HidePortrait then pcall(_G.ButtonFrameTemplate_HidePortrait, f) end
  end
  self.frame = f
  f:SetSize(1020, skinned and 660 or 620)
  -- resizable, with a grip in the bottom-right corner
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(960, 560, 2000, 1300) elseif f.SetMinResize then f:SetMinResize(960, 560) end
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(22, 22)
  grip:SetPoint("BOTTOMRIGHT", -8, 8)
  grip:SetFrameLevel(f:GetFrameLevel() + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); LootBrowser:Refresh() end)
  f:SetPoint("CENTER", 0, 20)
  f:SetFrameStrata("HIGH")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f:SetScale(HSQ.Settings:Get("uiScale"))
  table.insert(UISpecialFrames, "HearthsquareLootAtlas")
  local function setTitle(text)
    if parts then parts.title:SetText(text)
    elseif f.SetTitle then f:SetTitle(text) elseif type(f.TitleText) == "table" then f.TitleText:SetText(text) end
  end
  f.setTitle = setTitle
  local inset = parts and parts.content or (type(f.Inset) == "table") and f.Inset or f
  local state = { kind = "all", slot = "all", armor = "all", quality = 0, text = "", tab = "gear",
    usable = type(HSQ.DB.char) == "table" and HSQ.DB.char.atlasUsable == true }
  self.state = state

  -- filter bar
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -6)
  bar:SetPoint("TOPRIGHT", inset, "TOPRIGHT", -8, -6)
  bar:SetHeight(28)
  local kind = W.Dropdown(bar, 150, Atlas.Kinds(), function(v)
    state.kind = v
    -- into the open world and out of it again
    if v == "world" and state.inst ~= LootBrowser.WORLD then state.inst, state.zone, state.boss = LootBrowser.WORLD, nil, nil
    elseif v ~= "world" and state.inst == LootBrowser.WORLD then state.inst, state.zone, state.boss = nil, nil, nil end
    LootBrowser:Refresh()
  end)
  self.kindBox = kind
  kind:SetPoint("LEFT", 0, 0)
  W.AttachHelp(kind, L["Show"], Atlas.OUTDOORS and L["Dungeons, raids, or the open world: rare spawns and vendors by zone."]
    or L["Dungeons, raids, or both."])
  local search = W.EditBox(bar, 130)
  search:SetPoint("LEFT", kind, "RIGHT", 14, 0)
  -- The "Show" box offers only what the Atlas holds; with one choice it is left away.
  function LootBrowser:FitKinds()
    local kinds = Atlas.Kinds()
    local offered = false
    for _, k in ipairs(kinds) do
      if k.value == state.kind then offered = true end
    end
    if not offered then state.kind = "all" end
    kind.options = kinds
    kind:SetValue(state.kind)
    local several = #kinds > 1
    if kind.several ~= several then
      kind.several = several
      kind:SetShown(several)
      if LootBrowser.FitFilters then LootBrowser:FitFilters(several) end
      search:ClearAllPoints()
      if several then search:SetPoint("LEFT", kind, "RIGHT", 14, 0) else search:SetPoint("LEFT", bar, "LEFT", 4, 0) end
    end
  end
  local hint = W.Text(search, L["Search all loot..."], "GameFontDisableSmall")
  hint:SetPoint("LEFT", 4, 0)
  -- the search waits a quarter of a second after the last key; Enter and an empty box search at once
  local searchToken = 0
  local function searchNow(self)
    searchToken = searchToken + 1
    -- spaces around the words are not part of the search
    state.text = (self:GetText() or ""):match("^%s*(.-)%s*$") or ""
    LootBrowser:Refresh()
  end
  search:SetScript("OnTextChanged", function(self)
    hint:SetShown((self:GetText() or "") == "" and not self:HasFocus())
    local typed = (self:GetText() or ""):match("^%s*(.-)%s*$") or ""
    if typed == "" or not (C_Timer and C_Timer.After) then
      searchNow(self)
      return
    end
    searchToken = searchToken + 1
    local mine = searchToken
    C_Timer.After(0.25, function()
      if mine == searchToken then searchNow(self) end
    end)
  end)
  search:SetScript("OnEnterPressed", function(self)
    searchNow(self)
    self:ClearFocus()
  end)
  search:SetScript("OnEditFocusGained", function() hint:Hide() end)
  search:SetScript("OnEditFocusLost", function(self) hint:SetShown((self:GetText() or "") == "") end)
  self.searchBox = search
  W.AttachHelp(search, L["Search all loot"], L["Type part of an item name to search every dungeon and raid at once."])
  local slot = W.Dropdown(bar, 150, Atlas.SLOTS, function(v) state.slot = v; LootBrowser:Refresh() end)
  slot:SetPoint("LEFT", search, "RIGHT", 12, 0)
  local armor = W.Dropdown(bar, 125, Atlas.ARMOR, function(v) state.armor = v; LootBrowser:Refresh() end)
  armor:SetPoint("LEFT", slot, "RIGHT", 6, 0)
  local quality = W.Dropdown(bar, 140, Atlas.QUALITY, function(v) state.quality = v; LootBrowser:Refresh() end)
  quality:SetPoint("LEFT", armor, "RIGHT", 6, 0)
  -- With the "Show" box left away there is room: these two show their longest choice whole
  -- ("All armor types", "Uncommon or better") instead of cutting it.
  function LootBrowser:FitFilters(several)
    armor:SetWidth(several and 125 or 150)
    quality:SetWidth(several and 140 or 160)
  end
  local here = W.Button(bar, L["Where I am"], 100, function()
    local cur = Atlas:Current()
    if cur and Atlas:Instance(cur) then LootBrowser:Select(cur) else HSQ:Print(L["You're not in a dungeon or raid the Loot Atlas knows yet."]) end
  end)
  here:SetPoint("RIGHT", 0, 0)
  W.AttachHelp(here, L["Where I am"], L["Jump to the dungeon or raid you're in right now."])
  -- "Only what I can use": hides armor and weapons my class can never wear or wield
  local usable = CreateFrame("CheckButton", nil, bar, "UICheckButtonTemplate")
  usable:SetSize(24, 24)
  usable.label = W.Text(usable, L["Only what I can use"], "GameFontHighlightSmall")
  usable.label:SetPoint("LEFT", usable, "RIGHT", 2, 1)
  usable.label:SetWordWrap(false)
  W.FitText(usable.label, 104, 8) -- a long translation shrinks instead of running into the next button
  usable:SetPoint("RIGHT", here, "LEFT", -112, 0)
  usable:SetHitRectInsets(0, -108, 0, 0)
  usable:SetChecked(state.usable)
  usable:SetScript("OnClick", function(self)
    state.usable = self:GetChecked() and true or false
    if type(HSQ.DB.char) == "table" then HSQ.DB.char.atlasUsable = state.usable or nil end
    LootBrowser:Refresh()
  end)
  W.AttachHelp(usable, L["Only what I can use"], L["Hides armor and weapons your class can never wear or wield. Rings, necks, cloaks, trinkets and everything that is not gear stay."])
  self.usableBox = usable

  -- left: my loot lists, every item, then the dungeons and raids
  local left = CreateFrame("Frame", nil, f)
  left:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -8)
  left:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 8, 36)
  left:SetWidth(LEFT_W)
  panelBg(left)
  local insts = rowList(left, INST_ROW_H, function(r)
    -- each place shows its own painted plate as a small thumbnail (gold edge)
    r.frame = r:CreateTexture(nil, "ARTWORK", nil, 1)
    r.frame:SetSize(68, 38)
    r.frame:SetPoint("LEFT", 5, 0)
    r.frame:SetColorTexture(HSQ.Skin:Role("trimLine"))
    r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
    r.icon:SetPoint("TOPLEFT", r.frame, "TOPLEFT", 1, -1)
    r.icon:SetPoint("BOTTOMRIGHT", r.frame, "BOTTOMRIGHT", -1, 1)
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r.frame, "TOPRIGHT", 8, -2)
    r.name:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.name:SetWordWrap(false)
    r.line = W.Text(r, "", "GameFontDisableSmall")
    -- the second line may take two lines instead of ending in "..."
    r.line:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -2)
    r.line:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    W.SetWrap(r.line, 2)
    r:SetScript("OnClick", function(self) if self.data then LootBrowser:Select(self.data.name, self.data.zone) end end)
  end, function(r, inst)
    r.sel:SetShown(inst.name == state.inst)
    if inst.name == LootBrowser.LISTS then
      local scene = HSQ.Skin and HSQ.Skin:Scene("lootlists")
      if scene then
        HSQ.Skin:FitPlate(r.icon, scene, 66, 36)
      else
        r.icon:SetTexture(LootBrowser.LISTS_ICON)
        r.icon:SetTexCoord(0.07, 0.93, 0.3, 0.7)
      end
      r.name:SetText(L["My loot lists"])
      HSQ.Help:Anchor("atlas.lists", r)
      W.FitText(r.name, INST_NAME_W, 10)
      r.line:SetText(HSQ.Util.Plural(HSQ.Lists:Count(), L["1 list"], L["%d lists"]))
      return
    end
    if inst.name == LootBrowser.WORLD then
      -- the open world: the entry that opens it (its painting), or one of its zones
      local z = inst.zone and Atlas:Zone(inst.zone)
      local scene = not z and HSQ.Skin and HSQ.Skin:Scene("openworld")
      if scene then
        HSQ.Skin:FitPlate(r.icon, scene, 66, 36)
      else
        r.icon:SetTexture(Atlas.ZONE_ICON)
        r.icon:SetTexCoord(0.07, 0.93, 0.3, 0.7)
      end
      r.sel:SetShown(state.inst == LootBrowser.WORLD and (inst.zone == nil or inst.zone == state.zone))
      if z then
        r.name:SetText(z.name)
        r.line:SetText(LootBrowser.ZoneLine(z))
      else
        r.name:SetText(L["Open world"])
        r.line:SetText(HSQ.Util.Plural(#Atlas:World().zones, L["1 zone"], L["%d zones"]))
      end
      W.FitText(r.name, INST_NAME_W, 10)
      return
    end
    local plate = HSQ.Skin and HSQ.Skin:PlacePlate(inst.map, inst.name)
    if plate then
      HSQ.Skin:FitPlate(r.icon, plate, 66, 36)
    else
      r.icon:SetTexture(Atlas:Icon(inst))
      r.icon:SetTexCoord(0.07, 0.93, 0.3, 0.7)
    end
    r.name:SetText(Atlas:DisplayName(inst))
    W.FitText(r.name, INST_NAME_W, 10)
    local isHere = inst.name == Atlas:Current()
    local short = LootBrowser.ShortLine(inst)
    r.line:SetText(short .. (isHere and ((short ~= "" and ", " or "") .. "|cff40ff40" .. L["you are here"] .. "|r") or ""))
  end)
  insts:SetPoint("TOPLEFT", 2, -4)
  insts:SetPoint("BOTTOMRIGHT", -2, 4)
  self.insts = insts

  -- middle: the selected place's banner and bosses (or my lists)
  local mid = CreateFrame("Frame", nil, f)
  mid:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
  mid:SetPoint("BOTTOMLEFT", left, "BOTTOMRIGHT", 8, 0)
  mid:SetWidth(MID_W)
  panelBg(mid)
  self.mid = mid
  local banner = CreateFrame("Frame", nil, mid)
  banner:SetPoint("TOPLEFT", 0, 0)
  banner:SetPoint("TOPRIGHT", 0, 0)
  banner:SetHeight(BANNER_H)
  local glow = banner:CreateTexture(nil, "BACKGROUND", nil, 2)
  glow:SetPoint("TOPLEFT", 1, -1); glow:SetPoint("BOTTOMRIGHT", -1, 1)
  glow:SetColorTexture(1, 1, 1, 1)
  if glow.SetGradient and CreateColor then
    pcall(glow.SetGradient, glow, "VERTICAL", CreateColor(HSQ.Skin:Role("edge", 0.9)), CreateColor(HSQ.Skin:Role("pageShade", 0.9)))
  else
    glow:SetColorTexture(HSQ.Skin:Role("scrollTrack", 0.9))
  end
  -- picture, always centered (crests and emblems are centered everywhere)
  local pic = banner:CreateTexture(nil, "ARTWORK")
  pic:SetSize(56, 56)
  pic:SetPoint("TOP", banner, "TOP", 0, -10)
  pic:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  local frameTex = banner:CreateTexture(nil, "ARTWORK", nil, -1)
  frameTex:SetPoint("TOPLEFT", pic, "TOPLEFT", -2, 2)
  frameTex:SetPoint("BOTTOMRIGHT", pic, "BOTTOMRIGHT", 2, -2)
  frameTex:SetColorTexture(HSQ.Theme:Color("trim"))
  local instTitle = banner:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  -- bright with a dark edge, so it reads on the painting as well as on the plain panel
  instTitle:SetFont(HSQ.Skin:TitleFont(), HSQ.Skin:Size(17), "OUTLINE")
  instTitle:SetTextColor(HSQ.Skin:Role("chromeGold"))
  instTitle:SetShadowColor(HSQ.Skin:Role("shade", 0.9))
  instTitle:SetShadowOffset(1, -1)
  instTitle:SetPoint("TOP", pic, "BOTTOM", 0, -8)
  instTitle:SetWidth(MID_W - 12)
  instTitle:SetWordWrap(false)
  local instLine = W.Text(banner, "", "GameFontHighlightSmall", "CENTER")
  instLine:SetPoint("TOP", instTitle, "BOTTOM", 0, -2)
  instLine:SetWidth(MID_W - 12)
  W.SetWrap(instLine, 2)
  -- the place's painted plate behind the title, with a dark fade so the title reads
  local art = banner:CreateTexture(nil, "BACKGROUND", nil, 3)
  art:SetPoint("TOPLEFT", 1, -1); art:SetPoint("BOTTOMRIGHT", -1, 1)
  art:Hide()
  local shade = banner:CreateTexture(nil, "BACKGROUND", nil, 4)
  shade:SetPoint("BOTTOMLEFT", 1, 1); shade:SetPoint("BOTTOMRIGHT", -1, 1)
  shade:SetHeight(84)
  shade:SetColorTexture(1, 1, 1, 1)
  if shade.SetGradient and CreateColor then
    pcall(shade.SetGradient, shade, "VERTICAL", CreateColor(HSQ.Skin:Role("panel", 0.92)), CreateColor(HSQ.Skin:Role("panel", 0)))
  end
  shade:Hide()
  -- a dark strip under the name and the line, so both read on any painting
  local strip = banner:CreateTexture(nil, "BACKGROUND", nil, 5)
  strip:SetPoint("BOTTOMLEFT", 1, 1); strip:SetPoint("BOTTOMRIGHT", -1, 1)
  strip:SetHeight(STRIP_H)
  strip:SetColorTexture(HSQ.Skin:Role("panel", 0.8))
  strip:Hide()
  self.banner = { pic = pic, picFrame = frameTex, title = instTitle, line = instLine, art = art, shade = shade, strip = strip, frame = banner }

  local bosses = rowList(mid, BOSS_ROW_H, function(r)
    r.skull = r:CreateTexture(nil, "ARTWORK")
    r.skull:SetSize(16, 16)
    r.skull:SetPoint("LEFT", 8, 0)
    r.skull:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
    r.name = W.Text(r, "", "GameFontHighlight")
    r.name:SetPoint("LEFT", r.skull, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r, "RIGHT", -44, 0)
    W.SetWrap(r.name, 2) -- a long boss name takes two lines
    r.count = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.count:SetPoint("RIGHT", -6, 0)
    -- a boss with nothing recorded: its name greyed, and a line under it saying so
    r.note = W.Text(r, "", "GameFontDisableSmall")
    r.note:SetPoint("TOPLEFT", r, "TOPLEFT", 30, -16)
    r.note:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.note:SetWordWrap(false)
    r:SetScript("OnClick", function(self)
      local d = self.data
      if not d then return end
      LootBrowser.selected = nil
      if d.list then state.list = d.list else state.boss = d.boss end
      LootBrowser:Refresh()
    end)
    -- a row with a tip (the "Listed by the game" entry) explains itself on hover
    r:SetScript("OnEnter", function(self)
      local d = self.data
      if not (d and d.tip and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:AddLine(d.label, 1, 0.82, 0)
      GameTooltip:AddLine(d.tip, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end, function(r, b)
    r.name:SetText(b.label)
    local none = b.boss ~= nil and b.n == 0
    r.name:ClearAllPoints()
    if b.note then
      -- the "Listed by the game" entry: its name over a line saying the boss is not known, its count
      r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 30, -3)
      r.name:SetPoint("RIGHT", r, "RIGHT", -44, 0)
      W.SetWrap(r.name, nil)
      W.FitText(r.name, MID_W - 78, 9)
      r.name:SetTextColor(1, 1, 1)
      r.count:SetText(b.n)
      r.note:SetText(b.note)
      r.note:Show()
    elseif none then
      r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 30, -3)
      r.name:SetPoint("RIGHT", r, "RIGHT", -6, 0)
      W.SetWrap(r.name, nil)
      W.FitText(r.name, MID_W - 40, 9)
      r.name:SetTextColor(HSQ.Skin:Color(r.name, "muted")) -- a place with nothing recorded: the quiet ink of its surface
      r.count:SetText("")
      r.note:SetText(L["No recorded loot"])
      r.note:Show()
    else
      r.name:SetPoint("LEFT", r.skull, "RIGHT", 6, 0)
      r.name:SetPoint("RIGHT", r, "RIGHT", -44, 0)
      W.SetWrap(r.name, 2)
      W.FitText(r.name, 1000, 9)
      r.name:SetTextColor(1, 1, 1)
      r.count:SetText(b.n)
      r.note:SetText("")
      r.note:Hide()
    end
    if b.list then
      -- one of my lists: the Wishlist wears a star
      r.skull:SetTexture(b.wish and "Interface\\COMMON\\ReputationStar" or "Interface\\Buttons\\UI-GuildButton-PublicNote-Up")
      r.skull:SetTexCoord(0, b.wish and 0.5 or 1, 0, b.wish and 0.5 or 1)
      r.skull:Show()
      r.sel:SetShown(b.list == state.list)
    else
      r.skull:SetTexture(b.icon or "Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
      r.skull:SetTexCoord(0, 1, 0, 1)
      r.skull:SetShown(b.boss ~= nil and b.boss ~= Atlas.OTHER and b.boss ~= Atlas.DROPS and b.boss ~= Atlas.UNLISTED)
      r.sel:SetShown(b.boss == state.boss)
    end
  end)
  bosses:SetPoint("TOPLEFT", banner, "BOTTOMLEFT", 2, -6)
  bosses:SetPoint("BOTTOMRIGHT", -2, 4)
  self.bosses = bosses

  -- under my lists: making, naming and passing them on
  local tools = CreateFrame("Frame", nil, mid)
  tools:SetPoint("BOTTOMLEFT", 4, 4)
  tools:SetPoint("BOTTOMRIGHT", -4, 4)
  tools:SetHeight(LIST_TOOLS_H - 8)
  tools:Hide()
  self.listTools = tools
  local half = math.floor((MID_W - 8 - 4) / 2)
  local function tool(text, row, col, onClick, style, help)
    local b = W.Button(tools, text, col == 0 and (MID_W - 8) or half, onClick, style or "stone")
    b:SetPoint("TOPLEFT", tools, "TOPLEFT", col == 2 and (half + 4) or 0, -(row - 1) * 27)
    if help then W.AttachHelp(b, text, help) end
    return b
  end
  self.newBtn = tool(L["New list"], 1, 1, function() LootBrowser:AskNewList() end, "crimson",
    L["Start a list of your own, like \"Pre-raid set\" or \"Recipes to farm\". Your own lists are private."])
  self.loadBtn = tool(L["Load code"], 1, 2, function() LootBrowser:AskLoadCode() end, nil,
    L["Paste a list code from a friend. It becomes a new list of your own."])
  self.renameBtn = tool(L["Rename"], 2, 1, function() LootBrowser:AskRename() end)
  self.deleteBtn = tool(L["Delete"], 2, 2, function() LootBrowser:AskDelete() end)
  self.shareBtn = tool(L["Share code"], 3, 0, function() LootBrowser:ShowCode() end, nil,
    L["Shows a code for this list. Copy it and give it to a friend."])
  self.wishBtn = tool(L["Make it my Wishlist"], 4, 0, function() LootBrowser:AskMakeWishlist() end, nil,
    L["Replaces your Wishlist with this list. The Wishlist is the one list your guild sees."])

  -- under the boss list: what the Atlas knows about the place (level, zone, bosses, guild runs)
  local facts = CreateFrame("Frame", nil, mid)
  facts:Hide()
  local factRule = facts:CreateTexture(nil, "ARTWORK")
  factRule:SetHeight(1)
  factRule:SetPoint("TOPLEFT", 6, 0); factRule:SetPoint("TOPRIGHT", -6, 0)
  factRule:SetColorTexture(HSQ.Theme:Color("trim"))
  HSQ.Util.Crisp(factRule)
  facts.rows = {}
  for i = 1, FACTS_MAX do
    local label = W.Text(facts, "", "GameFontNormalSmall")
    label:SetWidth(FACT_LABEL_W)
    local value = W.Text(facts, "", "GameFontHighlightSmall", "RIGHT")
    value:SetWidth(MID_W - 16 - FACT_LABEL_W - 4)
    W.SetWrap(value, 2)
    facts.rows[i] = { label = label, value = value }
  end
  self.facts, self.factsH = facts, 0
  mid:SetScript("OnSizeChanged", function() LootBrowser:LayoutMid() end)

  -- right: items
  local right = CreateFrame("Frame", nil, f)
  right:SetPoint("TOPLEFT", mid, "TOPRIGHT", 8, 0)
  right:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -8, 36)
  self.right, self.leftCol = right, left
  -- items sit on a parchment page in the Hearthsquare look
  if skinned then Skin:Page(right) else panelBg(right) end
  local function headingColor() if skinned then return Skin:Color(right, "heading") end return HSQ.Theme:Color("heading") end
  local itemsTitle = right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  itemsTitle:SetFont(HSQ.Skin:TitleFont(), HSQ.Skin:Size(16), "")
  itemsTitle:SetTextColor(headingColor())
  itemsTitle:SetPoint("TOPLEFT", 10, -8)
  itemsTitle:SetPoint("RIGHT", right, "RIGHT", -10, 0)
  itemsTitle:SetJustifyH("LEFT")
  itemsTitle:SetWordWrap(false)
  -- set in the title font: shown in heading case, like every card heading
  local setItemsTitle = itemsTitle.SetText
  itemsTitle.SetText = function(fs, t) return setItemsTitle(fs, HSQ.Skin and HSQ.Skin.HeadingCase(t) or t) end
  self.itemsTitle = itemsTitle

  -- the kind tabs: gear, recipes, other, everything (each with its count)
  local tabBar = CreateFrame("Frame", nil, right)
  tabBar:SetHeight(24)
  tabBar:SetPoint("TOPLEFT", itemsTitle, "BOTTOMLEFT", 0, -6)
  tabBar:SetPoint("RIGHT", right, "RIGHT", -10, 0)
  self.tabBar, self.tabButtons = tabBar, {}
  -- (the row's width is known only once the window is laid out, and it changes with the window)
  tabBar:SetScript("OnSizeChanged", function() LootBrowser:PlaceTabs() end)
  for i, t in ipairs(LootBrowser.TABS) do
    local b = W.Button(tabBar, L[t.label], 90, function() LootBrowser:SelectTab(t.key) end, "stone")
    b.key, b.label = t.key, t.label
    self.tabButtons[i] = b
  end

  local items = rowList(right, ITEM_ROW_H, function(r)
    r.iconBorder = r:CreateTexture(nil, "ARTWORK", nil, 1)
    r.iconBorder:SetSize(38, 38)
    r.iconBorder:SetPoint("LEFT", 6, 0)
    r.iconBorder:SetColorTexture(1, 1, 1, 1)
    r.icon = r:CreateTexture(nil, "ARTWORK", nil, 2)
    r.icon:SetPoint("TOPLEFT", r.iconBorder, "TOPLEFT", 2, -2)
    r.icon:SetPoint("BOTTOMRIGHT", r.iconBorder, "BOTTOMRIGHT", -2, 2)
    r.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    -- a tick on the picture when I have the item (my lists)
    r.check = r:CreateTexture(nil, "OVERLAY")
    r.check:SetSize(20, 20)
    r.check:SetPoint("BOTTOMRIGHT", r.iconBorder, "BOTTOMRIGHT", 5, -4)
    r.check:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    -- a side's crest: at the right of a quest row, before a side's heading
    r.crest = r:CreateTexture(nil, "OVERLAY")
    r.crest:SetSize(26, 26)
    r.crest:Hide()
    -- a quest row: the game's quest mark before its words (no picture frame), its chain step after them
    r.mark = r:CreateTexture(nil, "ARTWORK", nil, 2)
    r.mark:SetSize(24, 24)
    r.mark:SetPoint("CENTER", r, "LEFT", 20, 0)
    r.mark:Hide()
    r.step = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.step:SetWordWrap(false)
    r.step:Hide()
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 8, -3)
    r.name:SetPoint("RIGHT", r, "RIGHT", -(RIGHT_TEXT_W + CHANCE_W + 14), 0)
    r.name:SetWordWrap(false)
    r.kind = W.Text(r, "", "GameFontHighlightSmall")
    r.kind:SetPoint("BOTTOMLEFT", r.iconBorder, "BOTTOMRIGHT", 8, 3)
    r.kind:SetPoint("RIGHT", r, "RIGHT", -(RIGHT_TEXT_W + CHANCE_W + 14), 0)
    r.kind:SetWordWrap(false)
    r.chance = W.Text(r, "", "GameFontHighlightSmall", "RIGHT")
    r.chance:SetPoint("TOPRIGHT", -8, -6)
    r.chance:SetWidth(CHANCE_W)
    r.chance:SetWordWrap(false)
    r.where = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.where:SetPoint("TOPRIGHT", -(8 + CHANCE_W), -6)
    r.where:SetWidth(RIGHT_TEXT_W)
    r.where:SetWordWrap(false)
    r.tag = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.tag:SetPoint("BOTTOMRIGHT", -8, 6)
    r.tag:SetWidth(RIGHT_TEXT_W + CHANCE_W)
    r.tag:SetWordWrap(false)
    -- a heading row: a boss or a place, with a rule under it
    r.head = r:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    r.head:SetFont(HSQ.Skin:TitleFont(), HSQ.Skin:Size(15), "")
    r.head:SetTextColor(headingColor())
    r.head:SetPoint("BOTTOMLEFT", 10, 9)
    r.head:SetPoint("RIGHT", r, "RIGHT", -110, 0)
    r.head:SetJustifyH("LEFT")
    r.head:SetWordWrap(false)
    r.headCount = W.Text(r, "", "GameFontDisableSmall", "RIGHT")
    r.headCount:SetPoint("BOTTOMRIGHT", -8, 10)
    r.rule = r:CreateTexture(nil, "ARTWORK")
    r.rule:SetHeight(1)
    r.rule:SetPoint("BOTTOMLEFT", 8, 5)
    r.rule:SetPoint("BOTTOMRIGHT", -8, 5)
    local tr, tg, tb = headingColor()
    r.rule:SetColorTexture(tr, tg, tb, 0.45)
    HSQ.Util.Crisp(r.rule)
    r:SetScript("OnClick", function(self, button)
      local d = self.data
      if not d or d.header then return end
      -- a quest: shown at the right of the list
      if d.quest then LootBrowser.questSel = d.quest.id; LootBrowser:RefreshItems(true) return end
      local link = linkFor(d.id)
      if IsModifiedClick and IsModifiedClick("CHATLINK") and link then HSQ.Util.InsertLink(link) return end
      if IsModifiedClick and IsModifiedClick("DRESSUP") and link and _G.DressUpItemLink then
        if HSQ.DressingRoom then HSQ.DressingRoom:Prepare(link) end
        pcall(_G.DressUpItemLink, link)
        return
      end
      LootBrowser.selected = d
      LootBrowser:RefreshItems(true)
      if button == "RightButton" then LootBrowser:Pick() end
    end)
    r:SetScript("OnDoubleClick", function(self)
      if self.data and not self.data.header and not self.data.quest then LootBrowser.selected = self.data; LootBrowser:Pick() end
    end)
    r:SetScript("OnEnter", function(self) LootBrowser.ShowTooltip(self, self.data) end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(r, d)
    local isHead = d.header ~= nil
    if not d.quest then
      LootBrowser.AnchorRow(r, false)
      r.mark:Hide(); r.step:Hide()
    end
    for _, part in ipairs({ r.iconBorder, r.icon, r.name, r.kind, r.where, r.chance, r.tag }) do part:SetShown(not isHead) end
    for _, part in ipairs({ r.head, r.headCount, r.rule }) do part:SetShown(isHead) end
    r:EnableMouse(not isHead)
    if isHead then
      r.head:SetText(HSQ.Skin and HSQ.Skin.HeadingCase(d.header) or d.header)
      r.headCount:SetText(d.countText or itemCount(d.count or 0))
      -- a side's heading on the Quests tab: its crest before the words
      local crest = d.side and HSQ.QuestBook.CREST[d.side]
      r.crest:ClearAllPoints()
      if crest then r.crest:SetAtlas(crest); r.crest:SetSize(26, 26); r.crest:SetPoint("BOTTOMLEFT", 8, 6); r.crest:Show() else r.crest:Hide() end
      r.head:SetPoint("BOTTOMLEFT", crest and 40 or 10, 9)
      r.check:Hide()
      r.sel:Hide()
      return
    end
    if d.quest then
      -- a quest of this place: its mark, its name, its level, then how it stands for me or who is on it
      LootBrowser.FillQuestRow(r, d)
      return
    end
    r.crest:Hide()
    local f2 = Atlas.Facts(d.id)
    local name, q = Atlas.NameOf(d.id)
    r.icon:SetTexture(f2.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    local cr, cg, cb = qualityColor(q)
    r.iconBorder:SetVertexColor(LootBrowser.BorderColor(q))
    r.name:SetText(name or (Atlas.IsUnknown(d.id) and L["Unknown item"] or L["Loading..."]))
    if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(r, cr, cg, cb) end
    r.name:SetTextColor(cr, cg, cb)
    r.kind:SetText(kindText(d.id))
    local view = LootBrowser:View()
    local where, chance = LootBrowser.WhereParts(d, view)
    r.where:SetText(where)
    r.chance:SetText(chance)
    r.tag:SetText(LootBrowser.TagText(d, view))
    r.check:SetShown(d.got == true)
    r.sel:SetShown(LootBrowser.selected ~= nil and LootBrowser.selected.id == d.id)
  end)
  items:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", -8, -6)
  items:SetPoint("BOTTOMRIGHT", -2, 4)
  self.items = items
  self:BuildQuestPane(right, headingColor)

  -- empty-state message in the item panel: the kit's empty state, in its upper third
  self.emptyBox = W.Empty(right)
  self.empty = self.emptyBox.line

  -- bottom: actions and catalog status. Which buttons show depends on the view
  -- (see LootBrowser:PlaceButtons); they are laid out from the right.
  self.pickBtn = W.Button(f, L["Add to list"], 130, function() LootBrowser:Pick() end)
  self.addTo = W.Dropdown(f, 170, { { value = HSQ.Lists.WISH, label = "Wishlist" } }, function(v) LootBrowser:ChooseTarget(v) end)
  W.AttachHelp(self.addTo, L["Add to"], L["The list that \"Add to list\" fills. Choose \"New list...\" to start another."])
  self.reserveBtn = W.Button(f, L["Reserve"], 100, function() LootBrowser:Reserve() end, "stone")
  W.AttachHelp(self.reserveBtn, L["Reserve"], L["Send a reserve for this item to the loot master's open reserve sheet."])
  self.linkBtn = W.Button(f, L["Link in chat"], 110, function()
    local d = LootBrowser.selected
    local link = d and linkFor(d.id)
    if link then HSQ.Util.LinkInChat(link) end
  end, "stone")
  self.removeBtn = W.Button(f, L["Remove"], 100, function() LootBrowser:RemoveSelected() end, "stone")
  self.gotBtn = W.Button(f, L["I have this"], 130, function() LootBrowser:ToggleGot() end, "stone")
  W.AttachHelp(self.gotBtn, L["I have this"], L["Ticks the item as collected. Items you loot, carry or wear are ticked for you."])
  self.showBtn = W.Button(f, L["Show where it drops"], 160, function() LootBrowser:ShowSelectedPlace() end, "stone")
  -- on a place's Quests tab: straight to the group finder
  self.groupBtn = W.Button(f, L["Look for a group"], 150, function() LootBrowser:LookForGroup() end)
  W.AttachHelp(self.groupBtn, L["Look for a group"], L["Opens the group finder in Adventurers' Gate, where you can post that you want to run this place."])
  local status = W.Text(f, "", "GameFontDisableSmall")
  status:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", 10, 5)
  status:SetJustifyV("BOTTOM")
  W.SetWrap(status, 2) -- two lines, never cut
  self.status = status
  self.inset = inset
  HSQ.Help:Anchor("atlas.kind", kind)
  HSQ.Help:Anchor("atlas.search", search)
  HSQ.Help:Anchor("atlas.here", here)
  HSQ.Help:Anchor("atlas.places", left)
  HSQ.Help:Anchor("atlas.bosses", mid)
  HSQ.Help:Anchor("atlas.tabs", tabBar)
  HSQ.Help:Anchor("atlas.items", items)
  HSQ.Help:Anchor("atlas.add", self.pickBtn)

  for _, ev in ipairs({ "ATLAS_CHANGED", "LEDGER_CHANGED", "RESERVES_CHANGED", "FINDER_CHANGED", "LISTS_CHANGED", "QUESTS_UPDATED" }) do
    HSQ:On(ev, function() if f:IsShown() then LootBrowser:Refresh() end end)
  end
  HSQ:On("ATLAS_NAMES", function() if f:IsShown() then LootBrowser:RefreshItems(true) end end)
  f:SetScript("OnHide", function() W.CloseDropdown() end)
  -- the page behind the Atlas (the Loot Office, say) dims while it is open
  W.Dim(f)
end

---------------------------------------------------------------------------
-- what is on screen
---------------------------------------------------------------------------
-- kind = false leaves the tab out (for counting every tab)
function LootBrowser:Filters(noKind)
  local s = self.state
  -- (the Quests tab is not a kind of item: counts beside the bosses then cover all loot)
  return { slot = s.slot, armor = s.armor, quality = s.quality, text = s.text, kind = (not noKind and s.tab ~= "quests") and s.tab or nil,
    usableBy = s.usable and HSQ.Supplies and HSQ.Supplies.MyClass and HSQ.Supplies.MyClass() or nil }
end

function LootBrowser:InLists() return self.state.inst == self.LISTS end
function LootBrowser:Picking() return self.opts ~= nil and self.opts.onPick ~= nil end

-- Is the Quests tab of a dungeon or raid showing?
function LootBrowser:InQuests()
  local s = self.state
  return s.tab == "quests" and s.text == "" and s.inst ~= nil and s.inst ~= self.LISTS and s.inst ~= Atlas.ALL
end

-- Which kind of item list is showing: "list", "wide", "boss" or "place".
function LootBrowser:View()
  local s = self.state
  if s.text ~= "" then return "wide" end
  if s.inst == self.LISTS then return "list" end
  if s.inst == Atlas.ALL then return "wide" end
  if s.inst == self.WORLD then return "zone" end
  return s.boss and "boss" or "place"
end

-- The small line under "where it drops": my lists first, then the other
-- bosses, then how the Atlas knows about the drop.
function LootBrowser.TagText(d, view)
  if view == "list" then return d.got and L["collected"] or "" end
  local on = HSQ.Lists:Has(d.id)
  if #on > 0 then
    local names = {}
    for i, l in ipairs(on) do if i <= 2 then names[#names + 1] = l.title end end
    return HSQ.Theme:PageHex("gold") .. string.format(L["on: %s"], table.concat(names, ", ") .. (#on > 2 and (" +" .. (#on - 2)) or "")) .. "|r"
  end
  if view == "boss" and d.bosses then return LootBrowser.AlsoText(d) end
  if d.world == true then
    -- the open world: a vendor's limited stock, a rare's level
    if d.limited then return string.format(L["Limited stock: %d"], d.limited) end
    return ""
  end
  if type(d.world) == "table" then return LootBrowser.WorldTag(d.world) end
  -- ForeverDB's players saw it: an item new in Forever on an older boss, else seen there
  if d.confirmed == "forever" then
    local inst = d.inst and Atlas:Instance(d.inst)
    if d.source == "forever" and inst and not inst.forever and (d.id or 0) >= Atlas.FOREVER_ITEM_MIN then return "|cff40ff40" .. L["new in Forever"] .. "|r" end -- fixed color: the Atlas's Forever green
    return "|cff40ff40" .. L["seen in Forever"] .. "|r" -- fixed color: the Atlas's Forever green
  end
  if d.confirmed then return "|cff40ff40" .. L["confirmed on Forever"] .. "|r" end
  if d.source == "client" then return L["listed by the game"] end
  if d.source == "sighted" then return L["seen by Hearthsquare players"] end
  if d.source == "mine" then return L["seen by you"] end
  if d.source == "guild" then return L["seen by the guild"] end
  return ""
end

-- The small line of an open-world search row: how it is had.
function LootBrowser.WorldTag(s)
  if s.kind == "vendor" then return string.format(L["Sold by %s"], s.name) end
  if s.kind == "rare" then return string.format(L["Drops from %s"], s.name) end
  return string.format(L["Drops from %s"], s.name)
end

-- "3 rare spawns, 2 vendors" under a zone's name
function LootBrowser.ZoneLine(z)
  local parts = {}
  if #z.rares > 0 then parts[#parts + 1] = HSQ.Util.Plural(#z.rares, L["1 rare spawn"], L["%d rare spawns"]) end
  if #z.vendors > 0 then parts[#parts + 1] = HSQ.Util.Plural(#z.vendors, L["1 vendor"], L["%d vendors"]) end
  if #parts == 0 then parts[1] = itemCount(z.count) end
  return table.concat(parts, ", ")
end

-- The item's own tooltip, then every boss that drops it.
function LootBrowser.ShowTooltip(owner, d)
  if not d or d.header then return end
  if d.quest then
    -- everyone on the quest, with how far along they are
    local q = d.quest
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(q.title, 1, 0.82, 0)
    local standing = LootBrowser.QuestStanding(q, d.state or "open", d.why, d.left)
    if standing then GameTooltip:AddLine(standing, 1, 1, 1, true) end
    if #q.who == 0 then GameTooltip:AddLine(L["Nobody in the guild is on it right now"], 0.7, 0.7, 0.7, true) end
    for i, w in ipairs(q.who) do
      if i > 12 then GameTooltip:AddLine(string.format(L["and %d more"], #q.who - 12), 0.6, 0.6, 0.6) break end
      local progress = w.complete and L["Ready to hand in"] or ((w.total or 0) > 0 and string.format(L["%d of %d"], w.done or 0, w.total) or "")
      local name = (w.me and L["You"] or w.name) .. (w.online and "" or (" (" .. L["Offline"] .. ")"))
      if GameTooltip.AddDoubleLine then GameTooltip:AddDoubleLine(name, progress, 1, 1, 1, 0.75, 0.75, 0.75)
      else GameTooltip:AddLine(name .. "  " .. progress, 1, 1, 1) end
    end
    GameTooltip:Show()
    return
  end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if GameTooltip.SetItemByID then GameTooltip:SetItemByID(d.id) else GameTooltip:SetHyperlink("item:" .. d.id) end
  local sources = Atlas:Sources(d.id)
  if #sources > 0 then
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L["Drops from"], 1, 0.82, 0)
    for i = 1, math.min(#sources, TIP_SOURCES) do
      local s = sources[i]
      local where = s.bossLabel .. ", " .. s.instLabel
      local chance = s.chance and LootBrowser.ChanceText(s.chance) or ""
      if GameTooltip.AddDoubleLine then GameTooltip:AddDoubleLine(where, chance, 1, 1, 1, 0.75, 0.75, 0.75)
      else GameTooltip:AddLine(where .. "  " .. chance, 1, 1, 1) end
    end
    if #sources > TIP_SOURCES then GameTooltip:AddLine(string.format(L["and %d more"], #sources - TIP_SOURCES), 0.6, 0.6, 0.6) end
  end
  GameTooltip:AddLine(" ")
  GameTooltip:AddLine(L["Shift-click: link in chat. Ctrl-click: try it on. Double-click: choose it."], 0.6, 0.6, 0.6, true)
  GameTooltip:Show()
end

function LootBrowser:Select(instName, zone)
  self.state.inst = instName
  self.state.boss = nil
  if instName == self.WORLD then
    -- the open world: the zone picked (or the first), and the "Show" choice follows
    self.state.zone = zone
    self.state.kind = "world"
    if self.kindBox and self.kindBox.SetValue then self.kindBox:SetValue("world") end
  elseif self.state.kind == "world" and instName ~= self.LISTS and instName ~= Atlas.ALL then
    -- a dungeon or raid from the open world: back to all of them
    self.state.kind = "all"
    if self.kindBox and self.kindBox.SetValue then self.kindBox:SetValue("all") end
  end
  self.selected = nil
  -- (words typed a moment ago that the search still waits on count too)
  local typed = self.searchBox and self.searchBox.GetText and self.searchBox:GetText()
  if (self.state.text ~= "" or (type(typed) == "string" and typed ~= "")) and self.searchBox then
    -- choosing a place leaves a search (clearing the box refreshes the window)
    self.state.text = ""
    self.searchBox:SetText("")
    self.searchBox:ClearFocus()
  end
  self:Refresh()
end

-- From a place's Quests tab to the group finder.
function LootBrowser:LookForGroup()
  HSQ.MainWindow:Show()
  HSQ.MainWindow:Open("gate")
  local page = HSQ.MainWindow.pages and HSQ.MainWindow.pages.gate
  local tabs = page and page.body and page.body.tabs
  if tabs and tabs.Select then pcall(tabs.Select, tabs, "finder") end
end

function LootBrowser:SelectTab(key)
  self.state.tab = key
  self.selected = nil
  self:Refresh()
end

-- Tab labels with their counts; the chosen one is lit.
function LootBrowser:ShowTabs(counts, hidden)
  self.tabBar:SetShown(not hidden)
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  for _, b in ipairs(self.tabButtons) do
    local n = counts and counts[b.key]
    local text = L[b.label] .. (n and (" (" .. n .. ")") or "")
    -- (measured free: a tab that was narrowed before must not measure its cut words)
    local fs = b.GetFontString and b:GetFontString()
    if fs and fs.SetWidth then fs:SetWidth(0) end
    b:SetText(text)
    b.tabWide = fitWidth(b, text, 70, 24)
    -- the Quests tab belongs to a place: gone in searches, the whole-game list and my lists
    b.tabOffered = not hidden and (b.key ~= "quests" or self.questsOffered == true)
    b:SetShown(b.tabOffered)
    if skinned then b:SetStyle(b.key == self.state.tab and "gold" or "stone")
    elseif b.key == self.state.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
  self.tabCounts = counts
  self:PlaceTabs()
end

-- The tabs in a row. Five of them with their counts ("Everything (68)", "Quests (14)")
-- can need more room than the panel has: then every tab gives up the same share, so the
-- last one never runs over the window's frame.
function LootBrowser.TabWidths(wide, room, gap)
  local total, out = 0, {}
  for _, w in ipairs(wide) do total = total + w end
  local space = (type(room) == "number" and room > 100) and (room - gap * math.max(0, #wide - 1)) or nil
  local scale = (space and total > space and total > 0) and (space / total) or 1
  for i, w in ipairs(wide) do out[i] = (scale < 1) and math.max(40, math.floor(w * scale)) or w end
  return out, scale < 1
end

function LootBrowser:PlaceTabs()
  if not self.tabBar or not self.tabButtons then return end
  local shown, wide = {}, {}
  for _, b in ipairs(self.tabButtons) do
    if b.tabOffered and b.tabWide then shown[#shown + 1] = b; wide[#wide + 1] = b.tabWide end
  end
  local widths, tight = LootBrowser.TabWidths(wide, self.tabBar:GetWidth(), 4)
  local x = 0
  for i, b in ipairs(shown) do
    local w = widths[i]
    b:SetWidth(w)
    b:ClearAllPoints()
    b:SetPoint("LEFT", self.tabBar, "LEFT", x, 0)
    x = x + w + 4
    -- a narrowed tab cuts its words at its own edge
    local fs = b.GetFontString and b:GetFontString()
    if fs and fs.SetWidth and fs.SetWordWrap then
      fs:SetWordWrap(false)
      fs:SetWidth(tight and math.max(10, w - 8) or 0)
    end
  end
end

-- The buttons along the bottom, right to left, for the view that is showing.
function LootBrowser:PlaceButtons()
  local picking, lists = self:Picking(), self:InLists() and self.state.text == ""
  local all = { self.pickBtn, self.addTo, self.reserveBtn, self.linkBtn, self.removeBtn, self.gotBtn, self.showBtn, self.groupBtn }
  local show
  if self:InQuests() then
    show = { self.groupBtn }
  elseif picking then
    show = { self.pickBtn, self.linkBtn }
  elseif lists then
    show = { self.removeBtn, self.gotBtn, self.showBtn, self.linkBtn }
  else
    show = { self.pickBtn, self.addTo }
    local sheet = HSQ.Reserves and HSQ.Reserves.remote
    if sheet ~= nil and sheet.open and not sheet.locked then show[#show + 1] = self.reserveBtn end
    show[#show + 1] = self.linkBtn
  end
  local shown = {}
  for _, b in ipairs(show) do shown[b] = true end
  for _, b in ipairs(all) do b:SetShown(shown[b] == true) end
  local prev
  for _, b in ipairs(show) do
    b:ClearAllPoints()
    if prev then b:SetPoint("RIGHT", prev, "LEFT", -6, 0) else b:SetPoint("BOTTOMRIGHT", self.inset, "BOTTOMRIGHT", -8, 4) end
    prev = b
  end
  self.status:ClearAllPoints()
  self.status:SetPoint("BOTTOMLEFT", self.inset, "BOTTOMLEFT", 10, 5)
  self.status:SetPoint("BOTTOMRIGHT", prev, "BOTTOMLEFT", -10, 1)
  self.shownButtons = show
end

function LootBrowser:Refresh()
  if not self.frame then return end
  local s = self.state
  local Lists = HSQ.Lists
  if self.FitKinds then self:FitKinds() end
  -- the open world is out of the Atlas (Atlas.OUTDOORS): nothing leads into it
  if not Atlas.OUTDOORS and (s.kind == "world" or s.inst == self.WORLD) then
    s.kind = "all"
    if s.inst == self.WORLD then s.inst, s.zone, s.boss = nil, nil, nil end
    if self.kindBox and self.kindBox.SetValue then self.kindBox:SetValue("all") end
  end
  -- a dungeon or raid opened while the open world was showing: back to all of them
  if s.kind == "world" and s.inst and s.inst ~= self.WORLD and s.inst ~= self.LISTS and s.inst ~= Atlas.ALL and Atlas:Instance(s.inst) then
    s.kind = "all"
    if self.kindBox and self.kindBox.SetValue then self.kindBox:SetValue("all") end
  end
  local world = s.kind == "world"
  local list = world and {} or Atlas:Instances(s.kind)
  -- the place you're in goes first
  local cur = not world and Atlas:Current()
  if cur then
    for i, inst in ipairs(list) do
      if inst.name == cur then table.remove(list, i); table.insert(list, 1, inst); break end
    end
  end
  if world then
    -- the open world: its zones instead of the dungeons
    local zones = Atlas:World().zones
    for _, z in ipairs(zones) do list[#list + 1] = { name = self.WORLD, zone = z.map } end
    if s.inst == nil or s.inst == self.WORLD then
      s.inst = self.WORLD
      if not (s.zone and Atlas:Zone(s.zone)) then s.zone, s.boss = zones[1] and zones[1].map or nil, nil end
    end
  elseif s.inst == self.WORLD then
    s.inst = nil
  end
  if s.inst and s.inst ~= self.LISTS and s.inst ~= self.WORLD and not Atlas:Instance(s.inst) then s.inst = nil end
  if not s.inst then s.inst = list[1] and list[1].name or self.LISTS end
  -- "My loot lists" sits at the top (below the place you're in). The whole
  -- game's items have no entry of their own: a search finds them from anywhere.
  local at = (cur and list[1] and list[1].name == cur) and 2 or 1
  -- the open world sits under them while dungeons are listed (when there is data for it)
  if not world and Atlas.OUTDOORS and Atlas:World().has then table.insert(list, at, { name = self.WORLD }) end
  table.insert(list, at, { name = self.LISTS })
  self.insts:SetData(list, true)

  local zone = s.inst == self.WORLD and s.zone and Atlas:Zone(s.zone) or nil
  local inst = s.inst ~= self.LISTS and s.inst ~= self.WORLD and s.inst and Atlas:Instance(s.inst)
  local filters = self:Filters()
  local inLists = s.inst == self.LISTS
  -- the Quests tab only exists on a dungeon or raid
  self.questsOffered = s.text == "" and inst ~= nil and inst ~= false
  if s.tab == "quests" and not self.questsOffered then s.tab = "gear" end
  self.listTools:SetShown(inLists)
  if inLists then
    self:ShowPlaceArt(nil, "lootlists")
    local all = Lists:All()
    if not s.list or not Lists:Get(s.list) then s.list = Lists:Target() end
    self.banner.pic:SetTexture(self.LISTS_ICON)
    self.banner.title:SetText(L["My loot lists"])
    self.banner.line:SetText(L["Only your Wishlist is shown to the guild."])
    local rows = {}
    for _, v in ipairs(all) do
      rows[#rows + 1] = { list = v.key, wish = v.wish, label = v.title, n = v.wish and v.count or (v.got .. "/" .. v.count) }
    end
    self.bosses:SetData(rows, true)
    local own = not Lists:IsWish(s.list)
    local ownWhy = L["Your Wishlist cannot be renamed or deleted."]
    self.renameBtn:SetEnabledWhy(own, ownWhy)
    self.deleteBtn:SetEnabledWhy(own, ownWhy)
    self.wishBtn:SetEnabledWhy(own, L["This is already your Wishlist."])
  elseif s.inst == self.WORLD then
    -- a zone of the open world: its rares, its vendors with limited stock, other drops
    self:ShowPlaceArt(nil, "openworld")
    self.banner.pic:SetTexture(Atlas.ZONE_ICON)
    self.banner.title:SetText(zone and zone.name or L["Open world"])
    self.banner.line:SetText(zone and LootBrowser.ZoneLine(zone) or "")
    local rows = {}
    if zone then
      rows[1] = { label = L["Everything here"], n = #Atlas:WorldItems(zone.map, nil, filters) }
      for _, src in ipairs(zone.sources) do
        rows[#rows + 1] = { boss = src.key, label = src.label, icon = src.icon, n = #Atlas:WorldItems(zone.map, src.key, filters) }
      end
    end
    self.bosses:SetData(rows, true)
  elseif inst then
    self.banner.pic:SetTexture(Atlas:Icon(inst))
    self:ShowPlaceArt(inst.map, nil, inst.name)
    self.banner.title:SetText(Atlas:DisplayName(inst))
    self.banner.line:SetText(LootBrowser.PlaceLine(inst))
    -- the numbers follow the tab and the filters
    local rows = { { label = L["All bosses"], n = Atlas:Count(inst.name, nil, filters) } }
    for _, b in ipairs(inst.bosses) do
      rows[#rows + 1] = { boss = b.name, label = bossName(b), n = Atlas:Count(inst.name, b.name, filters) }
    end
    -- last: the items the game lists here under no boss it has (Atlas.UNLISTED)
    if inst.unlisted then
      rows[#rows + 1] = { boss = Atlas.UNLISTED, label = bossName(inst.unlisted), n = Atlas:Count(inst.name, Atlas.UNLISTED, filters),
        note = L["Boss not known yet"], tip = L["The game's item data lists these items here. Which boss drops each is not known yet."] }
    end
    self.bosses:SetData(rows, true)
  else
    self:ShowPlaceArt(nil)
    self.banner.pic:SetTexture(Atlas.DUNGEON_ICON)
    self.banner.title:SetText(L["Loot Atlas"])
    self.banner.line:SetText("")
    self.bosses:SetData({})
  end

  self:ShowFacts(inst or zone)
  self:LayoutMid()
  local n, b, i = Atlas:Counts()
  if self:InQuests() and HSQ.QuestBook:Has() then
    -- the quest list's sources
    self.status:SetText(HSQ.QuestBook.CREDIT .. ". " .. Atlas.FOREVER_CREDIT .. ". " .. HSQ.QuestBook.CLASSIC_CREDIT .. ".")
  elseif s.inst == self.WORLD then
    -- the open world is all ForeverDB's: their credit
    self.status:SetText(Atlas.FOREVER_CREDIT .. ". " .. L["What players saw in the open world in WoW: Forever."])
  elseif n == 0 then
    self.status:SetText(L["The Loot Atlas fills in as you and your guild loot dungeons and raids."])
  elseif inst and inst.sources.forever then
    -- a dungeon new in Forever, filled from ForeverDB: their credit where their data shows
    self.status:SetText(Atlas.FOREVER_CREDIT .. ". " .. L["What players saw drop here. Chances come from few kills."]
      .. (inst.sources.client and (" " .. Atlas.EVERLOOK_CREDIT .. ".") or ""))
  elseif inst and inst.forever and inst.sources.client then
    -- a new dungeon nobody has looted yet: the bosses and items the game's own data names
    self.status:SetText(Atlas.EVERLOOK_CREDIT .. ". " .. L["Bosses and items as the game lists them. Drop chances are not known yet."])
  elseif Atlas:Index().hasData and inst and inst.sources.client then
    -- an older dungeon with rows the game's own data names: both credits come first (the
    -- line is cut at its end in a narrow window), the counts make room for them
    self.status:SetText((inst.sources.vanilla and (Atlas.FOREVER_CREDIT .. ". ") or "") .. Atlas.EVERLOOK_CREDIT .. ". "
      .. L["Vanilla loot tables (CMaNGOS Classic). Green: confirmed on Forever."])
  elseif Atlas:Index().hasData then
    self.status:SetText(string.format(L["%d dungeons and raids, %d bosses, %d items."], n, b, i) .. " " .. L["Vanilla loot tables (CMaNGOS Classic). Green: confirmed on Forever."]
      .. ((inst and inst.sources.vanilla) and (" " .. Atlas.FOREVER_CREDIT .. ".") or ""))
  else
    self.status:SetText(string.format(L["%d dungeons and raids, %d bosses, %d items."], n, b, i) .. " "
      .. L["Install Hearthsquare Loot Data for complete loot tables."])
  end
  self.pickBtn:SetText(self.opts and self.opts.pickLabel or L["Add to list"])
  -- the "Add to" picker: the Wishlist, my own lists, and a way to start another
  local targets = {}
  for _, v in ipairs(Lists:All()) do targets[#targets + 1] = { value = v.key, label = v.title } end
  targets[#targets + 1] = { value = self.NEW_LIST, label = "New list..." }
  self.addTo.value = Lists:Target()
  self.addTo:SetOptions(targets)
  self:PlaceButtons()
  self:RefreshItems()
end

---------------------------------------------------------------------------
-- the Quests tab
---------------------------------------------------------------------------
local QUEST_TEXT_X = 40        -- where a quest row's words start (its mark sits before them)
local CHAIN_FOLD = 8           -- a chain with more quests before it than this shows only the last ones at first
local CHAIN_TAIL = 5           -- how many of them it shows then
local LABEL_W = 82             -- the "Starts at" column of the quest page

-- Put a list mark (QuestBook.MARK: open, ready, on, locked, done) on a texture.
function LootBrowser.SetMark(tex, state)
  local m = HSQ.QuestBook.MARK[state] or HSQ.QuestBook.MARK.open
  if m.atlas then
    tex:SetAtlas(m.atlas)
  else
    tex:SetTexture(m.file)
    tex:SetTexCoord(0, 1, 0, 1)
  end
  if tex.SetDesaturated then tex:SetDesaturated(m.grey == true) end
end

-- An item row and a quest row place their words differently: a quest row has no picture frame and
-- no drop columns; its mark sits before the words, its chain step and its crest after them.
function LootBrowser.AnchorRow(r, quest, inset)
  local look = quest and ("q" .. (inset or 0)) or "i"
  if r.rowLook == look then return end
  r.rowLook = look
  r.name:ClearAllPoints(); r.kind:ClearAllPoints()
  if quest then
    r.name:SetPoint("TOPLEFT", r, "TOPLEFT", QUEST_TEXT_X, -6)
    r.kind:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", QUEST_TEXT_X, 6)
  else
    inset = RIGHT_TEXT_W + CHANCE_W + 14
    r.name:SetPoint("TOPLEFT", r.iconBorder, "TOPRIGHT", 8, -3)
    r.kind:SetPoint("BOTTOMLEFT", r.iconBorder, "BOTTOMRIGHT", 8, 3)
  end
  r.name:SetPoint("RIGHT", r, "RIGHT", -(inset or 8), 0)
  r.kind:SetPoint("RIGHT", r, "RIGHT", -(inset or 8), 0)
end

-- Fill a list row with a quest: its mark, its name, its second line, its chain step and its side's crest.
function LootBrowser.FillQuestRow(r, d)
  local q = d.quest
  r.iconBorder:Hide(); r.icon:Hide()
  LootBrowser.SetMark(r.mark, d.state)
  r.mark:Show()
  r.name:SetText(q.title)
  local role = d.state == "done" and "muted" or "heading"
  local hr, hg, hb = HSQ.Theme:Color(role)
  if HSQ.Skin then hr, hg, hb = HSQ.Skin:Color(r, role) end
  r.name:SetTextColor(hr, hg, hb)
  r.kind:SetText(LootBrowser.QuestLine(q, d.state, d.left))
  local crest = q.side and HSQ.QuestBook.CREST[q.side]
  local inset = 8
  r.crest:ClearAllPoints()
  if crest then
    r.crest:SetAtlas(crest)
    r.crest:SetSize(22, 22)
    r.crest:SetPoint("RIGHT", -8, 0)
    r.crest:Show()
    inset = 36
  else
    r.crest:Hide()
  end
  local step = (d.total or 1) > 1 and string.format(L["Step %d of %d"], d.step or 1, d.total) or ""
  r.step:SetText(step)
  r.step:ClearAllPoints()
  r.step:SetPoint("RIGHT", r, "RIGHT", -inset, 0)
  r.step:SetShown(step ~= "")
  if step ~= "" then
    local sw = r.step:GetStringWidth()
    inset = inset + ((type(sw) == "number" and sw > 0) and math.ceil(sw) or HSQ.Util.Chars(step) * 6) + 8
  end
  LootBrowser.AnchorRow(r, true, inset)
  r.where:SetText("")
  r.chance:SetText("")
  r.tag:SetText("")
  r.check:Hide()
  r.sel:SetShown(LootBrowser.questSel == q.id)
end

-- The rewards a quest always gives, without those that are among its choices. (The
-- data has an item in both lists for a few quests; the game offers it once, as a choice.)
function LootBrowser.FixedRewards(choices, fixed)
  local out = {}
  if type(fixed) ~= "table" then return out end
  local offered = {}
  if type(choices) == "table" then
    for _, id in ipairs(choices) do offered[id] = true end
  end
  for _, id in ipairs(fixed) do
    if not offered[id] then out[#out + 1] = id end
  end
  return out
end

-- The second line of a quest row: "Level 17, from 14", its class, then how it stands for me
-- (my progress, done, the quests still to do first) or who in the guild is on it.
function LootBrowser.QuestLine(q, state, left)
  local QB = HSQ.QuestBook
  local parts = {}
  local lv = q.ref and QB.LevelText(q.ref) or (q.level and string.format(L["Level %d"], q.level)) or ""
  if lv ~= "" then parts[#parts + 1] = lv end
  local cls = q.ref and QB.ClassText(q.ref)
  if cls then parts[#parts + 1] = cls end
  local mine = q.mine
  if mine and mine.complete then parts[#parts + 1] = L["Ready to hand in"]
  elseif mine and (mine.total or 0) > 0 then parts[#parts + 1] = string.format(L["You: %d of %d"], mine.done or 0, mine.total)
  elseif mine then parts[#parts + 1] = L["You are on it"]
  else
    if state == "done" then parts[#parts + 1] = L["Done"]
    elseif (left or 0) > 0 then parts[#parts + 1] = HSQ.Util.Plural(left, L["1 quest first"], L["%d quests first"]) end
    if #q.who > 0 then parts[#parts + 1] = HSQ.Quests.WhoText(q, 2) end
  end
  return table.concat(parts, ", ")
end

-- The rows of the Quests tab: my side first (quests for both sides with it), then the other side,
-- each under a heading with its crest. The first heading says how many guildmates are on them.
-- A row knows how its quest stands for me (state, why), its chain step and the quests still to do
-- first; the quests I have done sink to the bottom of their side.
function LootBrowser.QuestRows(quests, mySide, carriers, online)
  local QB = HSQ.QuestBook
  local own, other = {}, {}
  for _, q in ipairs(quests) do
    local row = { quest = q, id = -q.id, state = "open", step = 1, total = 1, left = 0 }
    if q.ref then
      row.state, row.why = QB:State(q.id, q.mine)
      row.step, row.total = QB:StepOf(q.id)
      if row.why == "chain" then row.left = (QB:Left(q.id)) end
    elseif q.mine then
      row.state = q.mine.complete and "ready" or "on"
    end
    local list = (q.side and mySide and q.side ~= mySide) and other or own
    list[#list + 1] = row
  end
  local rows = {}
  local summary = (carriers or 0) > 0 and string.format(L["%d on them, %d online"], carriers, online or 0) or nil
  local function group(list, side, title)
    if #list == 0 then return end
    rows[#rows + 1] = { header = title, side = side, count = #list,
      countText = summary or HSQ.Util.Plural(#list, L["1 quest"], L["%d quests"]) }
    summary = nil
    for _, r in ipairs(list) do if r.state ~= "done" then rows[#rows + 1] = r end end
    for _, r in ipairs(list) do if r.state == "done" then rows[#rows + 1] = r end end
  end
  if mySide then
    local theirs = mySide == "A" and "H" or "A"
    group(own, mySide, QB.SideName(mySide))
    group(other, theirs, QB.SideName(theirs))
  else
    group(own, nil, L["Quests"])
  end
  return rows
end

-- The Quests tab takes the bosses' column too: the list at the left, the chosen quest at its right.
function LootBrowser:QuestLayout(on)
  if not self.questPane or self.questLook == on then return end
  self.questLook = on
  self.mid:SetShown(not on)
  self.right:ClearAllPoints()
  self.right:SetPoint("TOPLEFT", on and self.leftCol or self.mid, "TOPRIGHT", 8, 0)
  self.right:SetPoint("BOTTOMRIGHT", self.inset, "BOTTOMRIGHT", -8, 36)
  self.items:ClearAllPoints()
  self.items:SetPoint("TOPLEFT", self.tabBar, "BOTTOMLEFT", -8, -6)
  if on then self.items:SetPoint("BOTTOMRIGHT", self.right, "BOTTOMLEFT", QUEST_LIST_W, 4)
  else self.items:SetPoint("BOTTOMRIGHT", self.right, "BOTTOMRIGHT", -2, 4) end
  self.questPane:SetShown(on)
end

-- The page of the chosen quest: its name and how it stands for me, the objective with what to
-- bring or kill, how to get it (who starts it, what it asks of me, where it is handed in), the
-- chain of quests before and after it, the story, the rewards, and who in the guild is on it.
function LootBrowser:BuildQuestPane(right, headingColor)
  local pane = CreateFrame("Frame", nil, right)
  pane:SetPoint("TOPLEFT", self.items, "TOPRIGHT", 14, 0)
  pane:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -6, 6)
  pane:Hide()
  local hr, hg, hb = headingColor()
  local rule = pane:CreateTexture(nil, "ARTWORK")
  rule:SetWidth(1)
  rule:SetPoint("TOPLEFT", -7, 0)
  rule:SetPoint("BOTTOMLEFT", -7, 0)
  rule:SetColorTexture(hr, hg, hb, 0.45)
  HSQ.Util.Crisp(rule)
  local sf = W.Scroll(pane)
  sf:SetPoint("TOPLEFT", 0, -2)
  sf:SetPoint("BOTTOMRIGHT", -16, 2)
  local c = sf.child
  pane.scroll, pane.child, pane.headingColor = sf, c, headingColor
  pane.crest = c:CreateTexture(nil, "ARTWORK")
  pane.title = c:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  pane.title:SetFont(HSQ.Skin:TitleFont(), HSQ.Skin:Size(17), "")
  pane.title:SetTextColor(hr, hg, hb)
  pane.title:SetJustifyH("LEFT")
  pane.title:SetWordWrap(true)
  pane.sub = W.Text(c, "", "GameFontHighlightSmall")
  pane.sub:SetJustifyH("LEFT")
  pane.sub:SetWordWrap(true)
  pane.pool, pane.rewards = {}, {}
  -- the page is laid out for its width: again when the window is sized
  if sf.HookScript then sf:HookScript("OnSizeChanged", function()
    if pane.row and pane:IsShown() and pane.laidFor ~= sf:GetWidth() then LootBrowser:ShowQuest(pane.row) end
  end) end
  self.questPane = pane
end

-- The pieces of the quest page, made once and reused: every maker returns something that can be
-- placed, shown and hidden.
local MAKE = {}

-- a heading with a rule under it and a small note at its right ("Quest chain" ... "7 steps")
function MAKE.head(pane)
  local f = CreateFrame("Frame", nil, pane.child)
  f:SetHeight(18)
  f.label = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f.label:SetFont(HSQ.Skin:TitleFont(), HSQ.Skin:Size(13), "")
  f.label:SetTextColor(pane.headingColor())
  f.label:SetPoint("BOTTOMLEFT", 0, 4)
  f.label:SetJustifyH("LEFT")
  f.note = W.Text(f, "", "GameFontDisableSmall", "RIGHT")
  f.note:SetPoint("BOTTOMRIGHT", 0, 4)
  local hr, hg, hb = pane.headingColor()
  f.rule = f:CreateTexture(nil, "ARTWORK")
  f.rule:SetHeight(1)
  f.rule:SetPoint("BOTTOMLEFT", 0, 0)
  f.rule:SetPoint("BOTTOMRIGHT", 0, 0)
  f.rule:SetColorTexture(hr, hg, hb, 0.35)
  HSQ.Util.Crisp(f.rule)
  return f
end

-- words that wrap
function MAKE.text(pane)
  local t = W.Text(pane.child, "", "GameFontHighlightSmall")
  t:SetWordWrap(true)
  return t
end

-- quieter words that wrap ("Drops from ...", a label)
function MAKE.quiet(pane)
  local t = W.Text(pane.child, "", "GameFontDisableSmall")
  t:SetWordWrap(true)
  return t
end

-- a line with a tick or a cross before it (something the quest asks of me)
function MAKE.check(pane)
  local f = CreateFrame("Frame", nil, pane.child)
  f.mark = f:CreateTexture(nil, "ARTWORK")
  f.mark:SetSize(14, 14)
  f.mark:SetPoint("TOPLEFT", 0, 0)
  f.text = W.Text(f, "", "GameFontHighlightSmall")
  f.text:SetPoint("TOPLEFT", 18, -1)
  f.text:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  f.text:SetWordWrap(true)
  return f
end

-- how the quest stands for me, as a small tag with a colored edge
function MAKE.chip(pane)
  local f = CreateFrame("Frame", nil, pane.child)
  f:SetHeight(18)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetColorTexture(HSQ.Skin:Role("wash"))
  f.bar = f:CreateTexture(nil, "ARTWORK")
  f.bar:SetWidth(3)
  f.bar:SetPoint("TOPLEFT", 0, 0)
  f.bar:SetPoint("BOTTOMLEFT", 0, 0)
  f.text = W.Text(f, "", "GameFontHighlightSmall")
  f.text:SetPoint("LEFT", 9, 0)
  f.text:SetWordWrap(false)
  return f
end

-- something to bring: its picture, its name, how many, and who drops it; hover for the item
function MAKE.item(pane)
  local b = CreateFrame("Button", nil, pane.child)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.10))
  b.border = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.border:SetSize(22, 22)
  b.border:SetPoint("TOPLEFT", 0, -1)
  b.border:SetColorTexture(1, 1, 1, 1)
  b.icon = b:CreateTexture(nil, "ARTWORK", nil, 2)
  b.icon:SetPoint("TOPLEFT", b.border, "TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", b.border, "BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.count = W.Text(b, "", "GameFontHighlightSmall", "RIGHT")
  b.count:SetPoint("TOPRIGHT", -2, -5)
  b.count:SetWordWrap(false)
  b.name = W.Text(b, "", "GameFontHighlightSmall")
  b.name:SetPoint("TOPLEFT", 30, -5)
  b.name:SetPoint("RIGHT", b.count, "LEFT", -6, 0)
  b.name:SetWordWrap(false)
  b.from = W.Text(b, "", "GameFontDisableSmall")
  b.from:SetPoint("TOPLEFT", 30, -20)
  b.from:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  b.from:SetWordWrap(false)
  b:SetScript("OnEnter", function(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not (GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, self.id)) then
      pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.id)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    local link = self.id and linkFor(self.id)
    if link and IsModifiedClick and IsModifiedClick("CHATLINK") then HSQ.Util.InsertLink(link) end
  end)
  return b
end

-- one quest of the chain: its number (a tick once I have done it), its name, where it starts,
-- and a thin line down to the next one. A step that is a quest of this place opens it.
function MAKE.step(pane)
  local b = CreateFrame("Button", nil, pane.child)
  b.hl = b:CreateTexture(nil, "HIGHLIGHT")
  b.hl:SetAllPoints(); b.hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.10))
  b.here = b:CreateTexture(nil, "BACKGROUND")
  b.here:SetAllPoints(); b.here:SetColorTexture(HSQ.Skin:Role("wash"))
  b.line = b:CreateTexture(nil, "ARTWORK")
  b.line:SetWidth(1)
  b.line:SetPoint("TOP", b, "TOPLEFT", 10, -18)
  b.line:SetPoint("BOTTOM", b, "BOTTOMLEFT", 10, -2)
  b.line:SetColorTexture(HSQ.Skin:Role("goldLine"))
  HSQ.Util.Crisp(b.line)
  b.num = W.Text(b, "", "GameFontHighlightSmall", "CENTER")
  b.num:SetPoint("TOPLEFT", 0, -3)
  b.num:SetWidth(20)
  b.tick = b:CreateTexture(nil, "ARTWORK")
  b.tick:SetSize(14, 14)
  b.tick:SetPoint("TOPLEFT", 3, -2)
  b.tick:SetTexture(HSQ.QuestBook.TICK)
  b.name = W.Text(b, "", "GameFontHighlightSmall")
  b.name:SetPoint("TOPLEFT", 26, -3)
  b.name:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  b.name:SetWordWrap(false)
  b.where = W.Text(b, "", "GameFontDisableSmall")
  b.where:SetPoint("TOPLEFT", 26, -17)
  b.where:SetPoint("RIGHT", b, "RIGHT", -2, 0)
  b.where:SetWordWrap(false)
  b:SetScript("OnClick", function(self)
    if self.open then LootBrowser.questSel = self.open; LootBrowser:RefreshItems(true) end
  end)
  return b
end

-- a line to click ("Show the 20 earlier quests")
function MAKE.link(pane)
  local b = CreateFrame("Button", nil, pane.child)
  b:SetHeight(18)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.10))
  b.text = W.Text(b, "", "GameFontNormalSmall")
  b.text:SetPoint("LEFT", 26, 0)
  b:SetScript("OnClick", function(self) if self.run then self.run() end end)
  return b
end

-- the giver's words, set apart: a wash behind them and a gold edge at their left
function MAKE.box(pane)
  local f = CreateFrame("Frame", nil, pane.child)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetColorTexture(HSQ.Skin:Role("wash"))
  f.bar = f:CreateTexture(nil, "ARTWORK")
  f.bar:SetWidth(2)
  f.bar:SetPoint("TOPLEFT", 0, 0)
  f.bar:SetPoint("BOTTOMLEFT", 0, 0)
  f.bar:SetColorTexture(HSQ.Skin:Role("goldLine"))
  f.text = W.Text(f, "", "GameFontHighlightSmall")
  f.text:SetPoint("TOPLEFT", 10, -6)
  f.text:SetWordWrap(true)
  return f
end

-- a small tile for something the quest gives beside items: a number over what it is
function MAKE.tile(pane)
  local f = CreateFrame("Frame", nil, pane.child)
  f:SetHeight(38)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  f.bg:SetColorTexture(HSQ.Skin:Role("wash"))
  f.value = W.Text(f, "", "GameFontNormal", "CENTER")
  f.value:SetPoint("TOPLEFT", 3, -5)
  f.value:SetPoint("TOPRIGHT", -3, -5)
  f.value:SetWordWrap(false)
  f.label = W.Text(f, "", "GameFontDisableSmall", "CENTER")
  f.label:SetPoint("BOTTOMLEFT", 3, 5)
  f.label:SetPoint("BOTTOMRIGHT", -3, 5)
  f.label:SetWordWrap(false)
  return f
end

-- The next free piece of a kind on the page.
local function piece(pane, kind)
  local pool = pane.pool[kind]
  if not pool then pool = { n = 0 }; pane.pool[kind] = pool end
  pool.n = pool.n + 1
  local p = pool[pool.n]
  if not p then p = MAKE[kind](pane); pool[pool.n] = p end
  p:ClearAllPoints()
  p:Show()
  return p
end

-- A reward on the quest page: its picture and name; hover for the item, shift-click to link it.
local function rewardButton(pane, i)
  local b = pane.rewards[i]
  if b then return b end
  b = CreateFrame("Button", nil, pane.child)
  b:SetHeight(34)
  local hl = b:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints(); hl:SetColorTexture(HSQ.Skin:Role("highlight", 0.10))
  b.border = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.border:SetSize(32, 32)
  b.border:SetPoint("LEFT", 0, 0)
  b.border:SetColorTexture(1, 1, 1, 1)
  b.icon = b:CreateTexture(nil, "ARTWORK", nil, 2)
  b.icon:SetPoint("TOPLEFT", b.border, "TOPLEFT", 2, -2)
  b.icon:SetPoint("BOTTOMRIGHT", b.border, "BOTTOMRIGHT", -2, 2)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.name = W.Text(b, "", "GameFontNormalSmall")
  b.name:SetPoint("LEFT", b.border, "RIGHT", 8, 0)
  b.name:SetPoint("RIGHT", b, "RIGHT", -4, 0)
  b.name:SetJustifyH("LEFT")
  W.SetWrap(b.name, 2)
  b:SetScript("OnEnter", function(self)
    if not self.id then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not (GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, self.id)) then
      pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. self.id)
    end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", function(self)
    local link = self.id and linkFor(self.id)
    if link and IsModifiedClick and IsModifiedClick("CHATLINK") then HSQ.Util.InsertLink(link) end
  end)
  pane.rewards[i] = b
  return b
end

-- How the chosen quest stands for me, in a few words, and whether that is good news:
-- text, true (good) / false (in the way) / nil (neither).
function LootBrowser.QuestStanding(row, state, why, left)
  local e = row.ref or {}
  local mine = row.mine
  if state == "ready" then return L["Ready to hand in"], true end
  if state == "on" then
    if mine and (mine.total or 0) > 0 then return string.format(L["You: %d of %d"], mine.done or 0, mine.total), nil end
    return L["You are on it"], nil
  end
  if state == "done" then return L["Done"], true end
  if state == "locked" then
    if why == "level" and e.m then return string.format(L["From level %d"], e.m), false end
    if why == "chain" then return HSQ.Util.Plural(left or 1, L["1 quest to do first"], L["%d quests to do first"]), false end
    return L["Not for this character"], false
  end
  if row.ref then return L["You can take it"], true end
  return nil
end

-- "0/12" from the game's own objective lines while I carry the quest: the line that names this thing.
local function progressOf(lines, name)
  if type(name) ~= "string" or name == "" then return nil end
  for _, o in ipairs(lines) do
    if o.total and o.total > 0 and o.text:find(name, 1, true) then return string.format("%d/%d", o.done or 0, o.total) end
  end
  return nil
end

-- Show one quest (a row of HSQ.Quests:ForPlace) on the page, or nothing.
function LootBrowser:ShowQuest(row)
  local pane = self.questPane
  if not pane then return end
  pane:SetShown(row ~= nil)
  if pane.row and row and pane.row.id ~= row.id then pane.unfolded = nil end
  pane.row, pane.shown = row, {}
  for _, pool in pairs(pane.pool) do
    for i = 1, #pool do pool[i]:Hide() end
    pool.n = 0
  end
  if not row then return end
  local QB = HSQ.QuestBook
  local e = row.ref or {}
  local c = pane.child
  local sw = pane.scroll:GetWidth()
  pane.laidFor = sw
  local w = math.max(160, type(sw) == "number" and sw or 300)
  c:SetWidth(w)
  local shown = pane.shown
  local function height(fs, least)
    local h = fs:GetStringHeight()
    return (type(h) == "number" and h > 0) and math.ceil(h) or (least or 12)
  end

  -- the top: its side's crest (a one-sided quest only), its name, its facts in one line, how it stands for me
  local crestW = 0
  if row.side and QB.CREST[row.side] then
    pane.crest:SetAtlas(QB.CREST[row.side])
    pane.crest:SetSize(36, 36)
    pane.crest:ClearAllPoints()
    pane.crest:SetPoint("TOPRIGHT", c, "TOPRIGHT", 0, 0)
    pane.crest:Show()
    crestW = 42
  else
    pane.crest:Hide()
  end
  local y = -2
  pane.title:ClearAllPoints()
  pane.title:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
  pane.title:SetWidth(w - crestW)
  pane.title:SetText(row.title or "")
  y = y - height(pane.title, 18) - 3
  local sub = {}
  local lv = row.ref and QB.LevelText(e) or (row.level and string.format(L["Level %d"], row.level)) or ""
  if lv ~= "" then sub[#sub + 1] = lv end
  if row.ref then sub[#sub + 1] = QB.SideName(row.side) end
  local cls = QB.ClassText(e)
  if cls then sub[#sub + 1] = cls end
  if e.rpt then sub[#sub + 1] = L["Repeatable"] end
  pane.sub:ClearAllPoints()
  pane.sub:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
  pane.sub:SetWidth(w - crestW)
  pane.sub:SetText(table.concat(sub, ", "))
  y = y - height(pane.sub) - 6
  local state, why = "open", nil
  if row.ref then state, why = QB:State(row.id, row.mine) elseif row.mine then state = row.mine.complete and "ready" or "on" end
  local left = why == "chain" and (QB:Left(row.id)) or 0
  local standing, good = LootBrowser.QuestStanding(row, state, why, left)
  if standing then
    local chip = piece(pane, "chip")
    chip:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
    chip.text:SetText(standing)
    local tw = chip.text:GetStringWidth()
    chip:SetWidth(math.min(w, ((type(tw) == "number" and tw > 0) and math.ceil(tw) or HSQ.Util.Chars(standing) * 6) + 18))
    if good == nil then chip.bar:SetColorTexture(HSQ.Skin:Role("goldLine"))
    else chip.bar:SetColorTexture(HSQ.Skin:Role(good and "good" or "bad", 1)) end
    shown[#shown + 1] = "Standing=" .. standing
    y = y - 20
  end
  y = math.min(y, -(crestW > 0 and 40 or 0))

  local function head(label, note)
    y = y - 8
    local h = piece(pane, "head")
    h:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
    h:SetWidth(w)
    h.label:SetText(label)
    h.note:SetText(note or "")
    y = y - 23
  end
  -- words at x, as wide as the page allows; returns their height
  local function words(kind, value, x, width)
    local t = piece(pane, kind)
    t:SetPoint("TOPLEFT", c, "TOPLEFT", x or 0, y)
    t:SetWidth(width or (w - (x or 0)))
    t:SetText(value)
    return height(t)
  end

  -- 1. the objective, and what to bring or kill
  local story, objective
  if row.mine then story, objective = QB.LogText(row.id) end
  objective = objective or QB.Objective(e.o)
  local lines = (row.mine or not (e.o or e.ni or e.nk)) and QB.GameObjectives(row.id) or {}
  local hasNeeds = (type(e.ni) == "table" and #e.ni > 0) or (type(e.nk) == "table" and #e.nk > 0)
  if objective or hasNeeds or #lines > 0 then
    head(L["Objective"])
    if objective then
      y = y - words("text", objective) - 6
      shown[#shown + 1] = "Objective=" .. objective
    end
    local ids = {}
    for _, need in ipairs(type(e.ni) == "table" and e.ni or {}) do
      local id, count, from = need[1], need[2] or 1, need[3]
      local b = piece(pane, "item")
      b:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
      b:SetWidth(w)
      b.id = id
      local name, q = Atlas.NameOf(id)
      b.name:SetText(name or L["Loading..."])
      b.border:SetVertexColor(LootBrowser.BorderColor(q))
      b.border:Show()
      b.icon:SetTexture(Atlas.Facts(id).icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
      b.count:SetText(progressOf(lines, name) or (count > 1 and string.format(L["%d needed"], count) or ""))
      b.from:SetText(from and string.format(L["Drops from %s"], from) or "")
      b:SetHeight(from and 36 or 26)
      ids[#ids + 1] = id
      shown[#shown + 1] = "Bring=" .. id .. "x" .. count .. (from and (" from " .. from) or "")
      y = y - (from and 38 or 28)
    end
    if #ids > 0 then HSQ.Items.Prefetch(ids) end
    for _, need in ipairs(type(e.nk) == "table" and e.nk or {}) do
      local name, count = need[1], need[2] or 1
      local b = piece(pane, "item")
      b:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
      b:SetWidth(w)
      b.id = nil
      b.name:SetText(name)
      b.border:Hide()
      b.icon:SetTexture("Interface\\TargetingFrame\\UI-TargetingFrame-Skull")
      b.icon:SetTexCoord(0, 1, 0, 1)
      b.count:SetText(progressOf(lines, name) or (count > 1 and string.format(L["%d needed"], count) or ""))
      b.from:SetText("")
      b:SetHeight(26)
      shown[#shown + 1] = "Kill=" .. name .. "x" .. count
      y = y - 28
    end
    if not hasNeeds then
      -- nothing in the data (a new Forever quest): the game's own lines, where it gives them
      for _, o in ipairs(lines) do
        local ck = piece(pane, "check")
        ck:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
        ck:SetWidth(w)
        ck.mark:SetShown(o.finished)
        ck.mark:SetTexture(QB.TICK)
        ck.text:SetText(o.text)
        local h = height(ck.text)
        ck:SetHeight(h + 2)
        shown[#shown + 1] = "Line=" .. o.text
        y = y - h - 4
      end
    end
  end

  -- 2. how to get it: who starts it, what it asks of me, where it is handed in
  local starts, startFrom = QB.StartText(e)
  local needs = row.ref and QB:Needs(row.id) or {}
  local ends = QB.Person(e.e, e.ez)
  if starts or #needs > 0 or ends then
    head(L["How to get it"])
    local vx = math.min(LABEL_W, math.floor(w * 0.32))
    local function fact(label, value, quiet)
      local top = y
      local lh = words("quiet", label, 0, vx - 6)
      y = y - words("text", value, vx) - 2
      if quiet then y = y - words("quiet", quiet, vx) - 2 end
      y = math.min(y, top - lh - 2) - 3
    end
    if starts then
      fact(L["Starts at"], starts, startFrom and string.format(L["Drops from %s"], startFrom) or nil)
      shown[#shown + 1] = "Starts at=" .. starts
    end
    if #needs > 0 then
      local top = y
      local lh = words("quiet", L["You need"], 0, vx - 6)
      for _, need in ipairs(needs) do
        local ck = piece(pane, "check")
        ck:SetPoint("TOPLEFT", c, "TOPLEFT", vx, y)
        ck:SetWidth(w - vx)
        ck.mark:SetShown(need.met ~= nil)
        if need.met ~= nil then ck.mark:SetTexture(need.met and QB.TICK or QB.CROSS) end
        ck.text:SetText(need.text)
        local h = height(ck.text)
        ck:SetHeight(h + 2)
        shown[#shown + 1] = "Need=" .. need.text .. (need.met == true and " (met)" or need.met == false and " (not met)" or "")
        y = y - h - 4
      end
      y = math.min(y, top - lh - 2) - 3
    end
    if ends then
      fact(L["Turn in"], ends)
      shown[#shown + 1] = "Turn in=" .. ends
    end
  end

  -- 3. the chain: every quest before it in order, this one, and what follows
  local before = row.ref and QB:Before(row.id) or {}
  local after = row.ref and QB:After(row.id) or {}
  if #before > 0 or #after > 0 then
    local _, total = QB:StepOf(row.id)
    head(L["Quest chain"], HSQ.Util.Plural(total, L["1 step"], L["%d steps"]))
    local here = {}
    for _, r in ipairs(self.items and self.items.data or {}) do if r.quest then here[r.quest.id] = true end end
    local function step(n, id, ref, kind, last)
      local b = piece(pane, "step")
      b:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
      b:SetWidth(w)
      local done = kind ~= "this" and QB.IsDone(id)
      b.tick:SetShown(done)
      b.num:SetText(done and "" or tostring(n))
      b.name:SetText(QB.Title(id, ref and ref.t))
      local where = kind == "this" and L["This quest"] or (ref and (QB.StartText(ref))) or ""
      b.where:SetText(where)
      b.here:SetShown(kind == "this")
      b.line:SetShown(not last)
      b.open = (kind ~= "this" and here[id]) and id or nil
      b.hl:SetShown(b.open ~= nil)
      b:EnableMouse(b.open ~= nil)
      local h = where ~= "" and 32 or 20
      b:SetHeight(h)
      shown[#shown + 1] = "Step " .. n .. "=" .. (ref and ref.t or tostring(id)) .. (done and " (done)" or "") .. (kind == "this" and " (this)" or "")
      y = y - h
    end
    local from = 1
    if #before > CHAIN_FOLD and pane.unfolded ~= row.id then
      from = #before - CHAIN_TAIL + 1
      local link = piece(pane, "link")
      link:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
      link:SetWidth(w)
      link.text:SetText(string.format(L["Show the %d earlier quests"], from - 1))
      link.run = function() pane.unfolded = row.id; LootBrowser:ShowQuest(pane.row) end
      shown[#shown + 1] = "Earlier=" .. (from - 1)
      y = y - 20
    end
    for i = from, #before do step(i, before[i].id, before[i].ref, "before", false) end
    step(#before + 1, row.id, e, "this", #after == 0)
    for i, s in ipairs(after) do step(#before + 2, s.id, s.ref, "after", i == #after) end
    y = y - 2
  end

  -- 4. the story: the giver's words (the game's own in my language while I carry the quest)
  story = story or QB.Objective(e.d)
  if story then
    head(L["Story"])
    local box = piece(pane, "box")
    box:SetPoint("TOPLEFT", c, "TOPLEFT", 0, y)
    box:SetWidth(w)
    box.text:SetWidth(w - 18)
    box.text:SetText(story)
    local h = height(box.text) + 12
    box:SetHeight(h)
    shown[#shown + 1] = "Story=" .. story
    y = y - h - 2
  end

  -- 5. the rewards: items two to a line, then experience, money and reputation as small tiles
  local k = 0
  local ids = {}
  local function rewards(label, note, list)
    if type(list) ~= "table" or #list == 0 then return end
    head(label, note)
    shown[#shown + 1] = label .. "=" .. #list
    local half = math.floor((w - 6) / 2)
    for j, id in ipairs(list) do
      k = k + 1
      local b = rewardButton(pane, k)
      local col = (j - 1) % 2
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", c, "TOPLEFT", col * (half + 6), y)
      b:SetWidth(half)
      b.id = id
      local name, q = Atlas.NameOf(id)
      local cr, cg, cb = qualityColor(q)
      if HSQ.Skin then cr, cg, cb = HSQ.Skin:QualityColor(b, cr, cg, cb) end
      b.name:SetText(name or L["Loading..."])
      b.name:SetTextColor(cr, cg, cb)
      b.border:SetVertexColor(LootBrowser.BorderColor(q))
      b.icon:SetTexture(Atlas.Facts(id).icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      b:Show()
      ids[#ids + 1] = id
      if col == 1 or j == #list then y = y - 38 end
    end
  end
  local gains = {}
  if type(e.xp) == "number" and e.xp > 0 then
    gains[#gains + 1] = { type(BreakUpLargeNumbers) == "function" and BreakUpLargeNumbers(e.xp) or tostring(e.xp), L["Experience"] }
  end
  local money = type(e.c) == "number" and e.c > 0 and LootBrowser.PriceText(e.c) or ""
  if money ~= "" then gains[#gains + 1] = { money, L["Money"] } end
  for _, r in ipairs(QB.Reputation(e)) do gains[#gains + 1] = { (r.points > 0 and "+" or "") .. r.points, r.name } end
  local spell = QB.SpellText(e)
  local hasChoice = type(e.ch) == "table" and #e.ch > 0
  local hasFixed = type(e.r) == "table" and #e.r > 0
  if hasChoice then
    rewards(L["Rewards"], L["Choose one"], e.ch)
    rewards(L["You will also receive"], nil, LootBrowser.FixedRewards(e.ch, e.r))
  elseif hasFixed then
    rewards(L["Rewards"], nil, e.r)
  elseif #gains > 0 or spell then
    head(L["Rewards"])
  end
  for i = k + 1, #pane.rewards do pane.rewards[i]:Hide(); pane.rewards[i].id = nil end
  if #ids > 0 then HSQ.Items.Prefetch(ids) end
  if spell then
    local text = string.format(L["You will learn: %s"], spell)
    y = y - words("text", text) - 6
    shown[#shown + 1] = text
  end
  if #gains > 0 then
    local per = math.min(3, #gains)
    local tw = math.floor((w - (per - 1) * 6) / per)
    for i, g in ipairs(gains) do
      local col = (i - 1) % 3
      local t = piece(pane, "tile")
      t:SetPoint("TOPLEFT", c, "TOPLEFT", col * (tw + 6), y)
      t:SetWidth(tw)
      t.value:SetText(g[1])
      t.label:SetText(g[2])
      shown[#shown + 1] = g[2] .. "=" .. g[1]
      if col == 2 or i == #gains then y = y - 44 end
    end
  end

  -- 6. who in the guild is on it
  local who = (#row.who > 0) and HSQ.Quests.WhoText(row, 6) or L["Nobody in the guild is on it right now"]
  head(L["Guildmates on it"])
  y = y - words("text", who) - 4
  shown[#shown + 1] = "Guildmates on it=" .. who
  c:SetHeight(math.max(10, -y + 8))
end

-- Fill the facts block under the boss list (nil for no place) and measure it.
function LootBrowser:ShowFacts(inst)
  local facts = self.facts
  local list = LootBrowser.PlaceFacts(inst)
  local y = 8
  for i, row in ipairs(facts.rows) do
    local fact = list[i]
    if fact then
      row.label:SetText(fact.label)
      row.value:SetText(fact.value)
      row.label:ClearAllPoints(); row.label:SetPoint("TOPLEFT", facts, "TOPLEFT", 8, -y)
      row.value:ClearAllPoints(); row.value:SetPoint("TOPRIGHT", facts, "TOPRIGHT", -8, -y)
      local vh = row.value:GetStringHeight()
      vh = (type(vh) == "number" and vh > 0) and vh or 12
      y = y + math.max(14, math.ceil(vh) + 2)
      row.label:Show(); row.value:Show()
    else
      row.label:Hide(); row.value:Hide()
    end
  end
  self.factList = list
  self.factsH = #list > 0 and (y + 4) or 0
  facts:SetHeight(math.max(1, self.factsH))
end

-- Place the boss list and the facts in the middle column. The facts sit right
-- under the last boss when there is room; with a long list they take the bottom
-- and the list shrinks (down to five rows); with less room than that they go.
function LootBrowser:LayoutMid()
  if not (self.mid and self.facts) then return end
  local midH = self.mid:GetHeight()
  if type(midH) ~= "number" then return end
  local inLists = self.state and self.state.inst == self.LISTS
  local base = inLists and LIST_TOOLS_H or 4
  local need = self.factsH + 8
  local avail = midH - BANNER_H - 6 - base
  local used = #(self.bosses.data or {}) * BOSS_ROW_H
  local listBottom, mode = base, "hide"
  if self.factsH > 0 and not inLists then
    if used + need <= avail then mode = "under"
    elseif avail - need >= 5 * BOSS_ROW_H then mode = "bottom"; listBottom = base + need end
  end
  self.bosses:ClearAllPoints()
  self.bosses:SetPoint("TOPLEFT", self.banner.frame, "BOTTOMLEFT", 2, -6)
  self.bosses:SetPoint("BOTTOMRIGHT", self.mid, "BOTTOMRIGHT", -2, listBottom)
  self.facts:ClearAllPoints()
  if mode == "under" then
    self.facts:SetPoint("TOPLEFT", self.mid, "TOPLEFT", 0, -(BANNER_H + 6 + used + 8))
    self.facts:SetPoint("TOPRIGHT", self.mid, "TOPRIGHT", 0, -(BANNER_H + 6 + used + 8))
  elseif mode == "bottom" then
    self.facts:SetPoint("BOTTOMLEFT", self.mid, "BOTTOMLEFT", 0, base)
    self.facts:SetPoint("BOTTOMRIGHT", self.mid, "BOTTOMRIGHT", 0, base)
  end
  self.facts:SetShown(mode ~= "hide")
  self.factsMode = mode
end

-- Painted plate in the banner when the place has one; the icon otherwise.
function LootBrowser:ShowPlaceArt(map, scene, name)
  local b = self.banner
  local path = HSQ.Skin and (HSQ.Skin:PlacePlate(map, name) or HSQ.Skin:Scene(scene))
  if path then
    HSQ.Skin:FitPlate(b.art, path, MID_W, BANNER_H)
    -- the small picture and its frame both go: the painting is the picture now
    b.art:Show(); b.shade:Show(); b.strip:Show(); b.pic:Hide(); b.picFrame:Hide()
    b.title:ClearAllPoints(); b.title:SetPoint("BOTTOM", b.frame, "BOTTOM", 0, 38)
  else
    b.art:Hide(); b.shade:Hide(); b.strip:Hide(); b.pic:Show(); b.picFrame:Show()
    b.title:ClearAllPoints(); b.title:SetPoint("TOP", b.pic, "BOTTOM", 0, -8)
  end
end

-- The rows of one of my lists: its items under the place each drops in.
-- Returns the rows of the chosen tab (without headings) and the list itself.
function LootBrowser:ListRows(filters)
  local view = HSQ.Lists:Get(self.state.list)
  local out = {}
  if not view then return out, nil end
  for _, place in ipairs(HSQ.Lists:Places(view.key)) do
    local title = place.inst and Atlas:DisplayName(place.inst) or (place.zone ~= "" and place.zone) or L["Place not known"]
    for _, w in ipairs(place.items) do
      if Atlas.Matches(w.id, filters) then
        out[#out + 1] = { id = w.id, inst = place.inst and place.inst.name or nil, zone = place.zone, place = title, got = w.got, listKey = view.key }
      end
    end
  end
  return out, view
end

function LootBrowser:RefreshItems(keepOffset)
  if not self.frame then return end
  local s = self.state
  local loose = self:Filters(true)
  local rows, capped, counts
  local worldShown = false
  -- count every tab over all rows, keep the rows of the chosen one
  local function split(all)
    counts = { gear = 0, recipe = 0, other = 0, all = #all }
    local out = {}
    for _, r in ipairs(all) do
      local k = Atlas.KindOf(r.id)
      counts[k] = counts[k] + 1
      if s.tab == "all" or s.tab == k then out[#out + 1] = r end
    end
    return out
  end
  if s.text ~= "" then
    -- dungeon and raid loot first, then every other item in the game with that name
    local found
    found, capped = Atlas:Search(loose, s.kind, 400)
    if not capped then
      -- then the open world (ForeverDB.net), then the rest of the game
      local seen = {}
      for _, r in ipairs(found) do seen[r.id] = true end
      for _, r in ipairs(Atlas.OUTDOORS and (Atlas:SearchWorld(loose, 400 - #found, seen)) or {}) do
        if #found < 400 then seen[r.id] = true; found[#found + 1] = r; worldShown = true end
      end
      for _, r in ipairs((Atlas:SearchAll(loose, 400 - #found + 50))) do
        if not seen[r.id] and #found < 400 then
          -- an item of the whole game no dungeon drops: where it is had in the open world
          if not r.inst then r.world = Atlas:WorldSource(r.id); worldShown = worldShown or r.world ~= nil end
          found[#found + 1] = r
        end
      end
      capped = #found >= 400
    end
    rows = split(found)
    self.itemsTitle:SetText(string.format(L["Search: \"%s\""], s.text) .. (capped and (" " .. L["(first 400)"]) or ""))
  elseif s.inst == self.LISTS then
    local found, view = self:ListRows(loose)
    rows = LootBrowser.Grouped(split(found), function(r) return r.zone end, function(_, first) return first.place end, true)
    self.itemsTitle:SetText(view and (view.title .. ": " .. (view.wish and itemCount(view.count)
      or string.format(L["%d of %d collected"], view.got, view.count))) or L["My loot lists"])
  elseif s.inst == self.WORLD then
    -- a zone: everything under its rares and vendors, or one of them
    local zone = s.zone and Atlas:Zone(s.zone)
    rows = split(zone and Atlas:WorldItems(zone.map, s.boss, loose) or {})
    if zone and not s.boss then
      rows = LootBrowser.Grouped(rows, function(r) return r.boss end, function(_, first) return first.bossLabel end)
    end
    local src = zone and s.boss and Atlas:ZoneSource(zone.map, s.boss)
    self.itemsTitle:SetText(src and src.label or (zone and zone.name or L["Open world"]))
  elseif s.inst and s.tab == "quests" then
    -- the place's quests: my side first, each side under its crest, carried ones first, then by level
    counts = Atlas:KindCounts(s.inst, s.boss, loose)
    local quests = HSQ.Quests:ForPlace(s.inst)
    local _, carriers, online = HSQ.Quests:Counts(s.inst)
    rows = LootBrowser.QuestRows(quests, HSQ.QuestBook.MySide(), carriers, online)
    counts.quests = #quests
    self.itemsTitle:SetText(Atlas:DisplayName(s.inst) .. ": " .. L["Quests"])
    HSQ.Quests:AskGuild()
  elseif s.inst then
    counts = Atlas:KindCounts(s.inst, s.boss, loose)
    counts.quests = #HSQ.Quests:ForPlace(s.inst)
    rows = Atlas:Items(s.inst, s.boss, self:Filters())
    local place = Atlas:Instance(s.inst)
    local bossRow = s.boss and place and place.bossByName[s.boss]
    if not s.boss then
      -- a heading per boss, in the order they are met; shared drops under their own
      rows = LootBrowser.Grouped(rows, function(r) return r.n > 1 and "*shared*" or r.boss end, function(k, first)
        if k == "*shared*" then return L["Drops from several bosses"] end
        if k == Atlas.OTHER then return L["Other drops"] end
        return first.bossLabel or first.boss
      end)
    end
    self.itemsTitle:SetText(s.boss and (bossRow and bossName(bossRow) or s.boss) or (Atlas:DisplayName(s.inst) .. ": " .. L["All bosses"]))
  else
    rows = {}
    self.itemsTitle:SetText(L["Loot Atlas"])
  end
  -- a place nobody has any loot or quest of: no tabs that all say "(0)", one empty state
  local here = (s.text == "" and s.inst and s.inst ~= self.LISTS and s.inst ~= Atlas.ALL) and Atlas:Instance(s.inst) or nil
  local brandNew = here ~= nil and here.count == 0 and counts ~= nil and (counts.quests or 0) == 0 and #rows == 0
  self.brandNew = brandNew
  self:ShowTabs(counts, brandNew)
  -- the picked item may have left the list (another tab, removed from a list)
  local still = false
  for _, r in ipairs(rows) do
    if self.selected and not r.header and not r.quest and r.id == self.selected.id then self.selected = r; still = true end
  end
  if not still then self.selected = nil end
  self.items:SetData(rows, keepOffset)
  -- ask the game ahead for the items it has not loaded yet (a few per frame)
  local ids = {}
  for _, r in ipairs(rows) do
    if not r.header and not r.quest and type(r.id) == "number" and r.id > 0 then ids[#ids + 1] = r.id end
  end
  HSQ.Items.Prefetch(ids)
  -- ForeverDB's open-world facts on screen in a search: their credit
  if worldShown then self.status:SetText(Atlas.FOREVER_CREDIT .. ". " .. L["Open-world sources are what players saw in WoW: Forever."]) end
  -- while the game is still naming the whole game's items, a search looks again by itself
  local stillNaming = false
  if s.text ~= "" then
    local done, total = Atlas:WarmProgress()
    stillNaming = total > 0 and done < total
    if stillNaming and not self.lookAgain then
      self.lookAgain = true
      C_Timer.After(2, function()
        LootBrowser.lookAgain = nil
        if LootBrowser.frame and LootBrowser.frame:IsShown() and LootBrowser.state.text ~= "" then LootBrowser:RefreshItems(true) end
      end)
    end
  end
  -- the Quests tab: the list at the left, the chosen quest (the first one at first) at its right
  local inQuests = self:InQuests()
  self:QuestLayout(inQuests)
  if inQuests then
    local chosen, first
    for _, r in ipairs(rows) do
      if r.quest then
        first = first or r.quest
        if r.quest.id == self.questSel then chosen = r.quest end
      end
    end
    chosen = chosen or first
    self.questSel = chosen and chosen.id or nil
    self.items:Refresh()
    self:ShowQuest(chosen)
  end
  -- a place of Forever nobody has any loot of: its bosses may be known already (a raid's are, from the game's own list)
  local function unknownLoot(place)
    if #place.bosses > 0 then
      return L["Loot not known yet. It fills in as you and your guildmates loot here, and with each data update."]
    elseif place.raid then
      return L["This raid is new in WoW: Forever. Its bosses and loot fill in here as you and your guildmates run it."]
    end
    return L["This dungeon is new in WoW: Forever. Its bosses and loot fill in here as you and your guildmates run it."]
  end
  local emptyText, emptySketch
  if #rows > 0 then
    emptyText = ""
  elseif s.inst == self.WORLD and s.text == "" and not Atlas:World().has then
    emptyText = L["Install Hearthsquare Loot Data to see rare spawns and vendors in the open world."]
  elseif s.inst == self.WORLD and s.text == "" and (counts and counts.all or 0) == 0 then
    emptyText = L["Nothing known in this zone yet."]
  elseif brandNew then
    emptySketch = "journal"
    emptyText = here.forever and unknownLoot(here)
      or L["Nothing in the Loot Atlas yet. Items appear here as you and your guildmates loot dungeons and raids."]
  elseif self:InQuests() then
    emptyText = HSQ.QuestBook:Has() and L["No quests known here yet. The list fills in as your guildmates pick them up, and with each data update."]
      or L["No quests known here yet. They appear as you and your guildmates pick them up. Only guildmates who share their dungeon quests are shown."]
  elseif s.text ~= "" and stillNaming then
    -- a search by name finds an item of the whole game only once the game has named it
    local done, total = Atlas:WarmProgress()
    emptyText = string.format(L["The game is still naming the items: %d of %d. A search by name finds more in a moment."], done, total)
  elseif s.text == "" and Atlas:Instance(s.inst) and Atlas:Instance(s.inst).forever and Atlas:Instance(s.inst).count == 0 then
    emptyText = unknownLoot(Atlas:Instance(s.inst))
  elseif s.text == "" and s.boss and Atlas:Instance(s.inst) and not Atlas:LootKnown(s.inst, s.boss) then
    -- a boss no source has any loot of, in a place with loot: no filter hides anything here
    emptyText = L["Loot not known yet. It fills in as you and your guildmates loot here, and with each data update."]
  elseif counts and counts.all > 0 then
    -- there is loot here, just not of this kind
    emptyText = L["Nothing of this kind here. Try another tab."]
  elseif s.inst == self.LISTS and s.text == "" then
    emptyText = L["This list is empty. Open a dungeon on the left, pick an item and press \"Add to list\"."]
  elseif Atlas:Counts() == 0 and s.text == "" then
    emptyText = L["Nothing in the Loot Atlas yet. Items appear here as you and your guildmates loot dungeons and raids."]
  else
    emptyText = L["No items match. Try another slot, armor type or quality."]
  end
  self.emptyBox:Set(emptyText, nil, emptySketch)
  local has = self.selected ~= nil
  -- dark buttons say why (the kit's disabled reason)
  local pickFirst = L["Pick an item first."]
  self.pickBtn:SetEnabledWhy(has, pickFirst)
  self.reserveBtn:SetEnabledWhy(has, pickFirst)
  self.linkBtn:SetEnabledWhy(has, pickFirst)
  self.removeBtn:SetEnabledWhy(has, pickFirst)
  self.gotBtn:SetEnabledWhy(has, pickFirst)
  self.showBtn:SetEnabledWhy(has and self.selected.inst ~= nil, has and L["No known place for this item."] or pickFirst)
  self.gotBtn:SetText((has and self.selected.got) and L["I don't have this"] or L["I have this"])
end

---------------------------------------------------------------------------
-- actions
---------------------------------------------------------------------------
function LootBrowser:Pick()
  local d = self.selected
  if not d then return end
  local link = linkFor(d.id) or ("item:" .. d.id)
  if self:Picking() then
    self.opts.onPick(d.id, link, d)
    if self.opts.closeOnPick ~= false then self.frame:Hide() end
    return
  end
  if self:InLists() and self.state.text == "" then return end -- already on the list being shown
  local key = HSQ.Lists:Target()
  local ok, why = HSQ.Lists:Add(key, link, d.inst)
  local view = HSQ.Lists:Get(key)
  if ok then HSQ:Print(string.format(L["Added to %s: %s"], view and view.title or L["Wishlist"], link)) elseif why then HSQ:Print(why) end
  self:RefreshItems(true)
end

function LootBrowser:Reserve()
  local d = self.selected
  local link = d and linkFor(d.id)
  if not link then HSQ:Print(L["That item is still loading. Try again in a moment."]) return end
  HSQ.Reserves:RequestReserve(link)
end

-- The "Add to" picker changed: another list, or start a new one.
function LootBrowser:ChooseTarget(value)
  if value ~= self.NEW_LIST then
    HSQ.Lists:SetTarget(value)
    return
  end
  self.addTo:SetValue(HSQ.Lists:Target())
  self:AskNewList(true)
end

-- Small questions with a text box (the game's own pop-up).
function LootBrowser:AskNewList(andAdd)
  -- one styled dialog inside the Atlas (the one Load code uses too, so only one is ever open)
  self:CodeDialog(L["Name your new list (for example \"Pre-raid set\"):"], "", function(text)
    local key, why = HSQ.Lists:Create(text)
    if not key then HSQ:Print(why) return end
    HSQ.Lists:SetTarget(key)
    self.state.list = key
    -- started from the "Add to" picker with an item picked: it goes straight on
    if andAdd and self.selected and not self.selected.header then self:Pick() end
    self:Refresh()
  end, L["Save"])
end

function LootBrowser:AskRename()
  local view = HSQ.Lists:Get(self.state.list)
  if not view or view.wish then return end
  self:CodeDialog(L["A new name for this list:"], view.title, function(text)
    local ok, why = HSQ.Lists:Rename(view.key, text)
    if not ok and why then HSQ:Print(why) end
    self:Refresh()
  end, L["Save"])
end

function LootBrowser:AskDelete()
  local view = HSQ.Lists:Get(self.state.list)
  if not view or view.wish then return end
  W.Confirm("HSQ_LIST_DELETE", string.format(L["Delete your list \"%s\" and everything on it (items: %d)?"], view.title, view.count), function()
    HSQ.Lists:Delete(view.key)
    self.state.list = nil
    self:Refresh()
  end)
end

function LootBrowser:AskMakeWishlist()
  local view = HSQ.Lists:Get(self.state.list)
  if not view or view.wish then return end
  W.Confirm("HSQ_LIST_TOWISH", string.format(L["Replace your Wishlist with \"%s\"?"], view.title), function()
    HSQ.Lists:MakeWishlist(view.key)
    self:Refresh()
  end)
end

-- A small window with one long text box: a list's code to copy, or a code to paste.
function LootBrowser:CodeDialog(prompt, text, onAccept, okText)
  local d = self.codeDialog
  if not d then
    d = CreateFrame("Frame", "HearthsquareListCode", UIParent, "BackdropTemplate")
    d:SetSize(440, 150)
    d:SetPoint("CENTER", 0, 90)
    d:SetFrameStrata("DIALOG")
    d:EnableMouse(true)
    W.DialogBackdrop(d)
    W.Dim(d, self.frame) -- the Loot Atlas behind it dims while it is open
    d.prompt = W.Text(d, "", "GameFontNormal")
    d.prompt:SetPoint("TOPLEFT", 22, -20)
    d.prompt:SetPoint("RIGHT", d, "RIGHT", -22, 0)
    d.prompt:SetWordWrap(true)
    d.box = W.EditBox(d, 396)
    d.box:SetPoint("BOTTOMLEFT", 22, 52)
    d.box:HookScript("OnEditFocusGained", function(box) box:HighlightText() end)
    d.ok = W.Button(d, L["Load"], 110, nil, "crimson")
    d.close = W.Button(d, L["Close"], 110, function() d:Hide() end, "stone")
    table.insert(UISpecialFrames, "HearthsquareListCode")
    self.codeDialog = d
  end
  d.prompt:SetText(prompt)
  d.ok:SetText(okText or L["Load"])
  d.box:SetText(text or "")
  if d.box.SetCursorPosition then d.box:SetCursorPosition(0) end
  d.ok:SetShown(onAccept ~= nil)
  d.ok:ClearAllPoints(); d.close:ClearAllPoints()
  if onAccept then
    d.ok:SetPoint("BOTTOMRIGHT", -20, 18)
    d.close:SetPoint("RIGHT", d.ok, "LEFT", -6, 0)
    d.ok:SetScript("OnClick", function() if onAccept(d.box:GetText() or "") ~= false then d:Hide() end end)
  else
    d.close:SetPoint("BOTTOMRIGHT", -20, 18)
  end
  d:Show()
  d.box:SetFocus()
  return d
end

function LootBrowser:ShowCode()
  local view = HSQ.Lists:Get(self.state.list)
  if not view then return end
  self:CodeDialog(string.format(L["The code for \"%s\". Copy it (Ctrl+C) and give it to a friend:"], view.title), HSQ.Lists:Export(view.key))
end

function LootBrowser:AskLoadCode()
  self:CodeDialog(L["Paste a list code here (Ctrl+V) and press Load. It becomes a new list of your own:"], "", function(text)
    local key, why = HSQ.Lists:Import(text)
    if not key then HSQ:Print(why) return false end
    self.state.list = key
    HSQ:Print(string.format(L["List loaded: %s"], HSQ.Lists:Get(key).title))
    self:Refresh()
  end)
end

function LootBrowser:RemoveSelected()
  local d = self.selected
  if not d or not self:InLists() then return end
  HSQ.Lists:Remove(self.state.list, d.id)
  self.selected = nil
  self:Refresh()
end

function LootBrowser:ToggleGot()
  local d = self.selected
  if not d then return end
  HSQ.Lists:SetGot(d.id, not d.got)
  self:Refresh()
end

-- From a list to the place (and the boss) the picked item drops in.
function LootBrowser:ShowSelectedPlace()
  local d = self.selected
  local inst = d and d.inst and Atlas:Instance(d.inst)
  if not inst then return end
  local boss = inst.where[d.id]
  local id = d.id
  self.state.tab = "all"
  self:Select(inst.name)
  self.state.boss = boss and boss.name or nil
  self:Refresh()
  for _, r in ipairs(self.items.data) do if r.id == id then self.selected = r end end
  self:RefreshItems(true)
end

-- opts: { title, pickLabel, onPick(id, link, row), closeOnPick, inst, lists, list }
function LootBrowser:Open(opts)
  if not self.frame then self:Build() end
  self.opts = opts
  self.frame.setTitle(opts and opts.title or L["Loot Atlas"])
  self.selected = nil
  local cur = Atlas:Current()
  local want = (opts and opts.inst) or cur
  if opts and opts.lists then
    self.state.inst, self.state.boss = self.LISTS, nil
    if opts.list and HSQ.Lists:Get(opts.list) then self.state.list = opts.list end
  elseif want and Atlas:Instance(want) then
    self.state.inst = want; self.state.boss = nil
  end
  self.frame:Show()
  self.frame:Raise()
  self:Refresh()
end

function LootBrowser:Toggle()
  if self.frame and self.frame:IsShown() then self.frame:Hide() else self:Open() end
end
