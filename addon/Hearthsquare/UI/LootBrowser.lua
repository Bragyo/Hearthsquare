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
LootBrowser.QUEST_ICON = "Interface\\GossipFrame\\AvailableQuestIcon"
LootBrowser.QUEST_DONE_ICON = "Interface\\GossipFrame\\ActiveQuestIcon"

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

-- "Head - Plate" style description of an item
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
  return table.concat(parts, " - ")
end

local function bossName(b) return b.name == Atlas.OTHER and L["Other drops"] or (b.label or b.name) end

-- "1 item" / "7 items"
local function itemCount(n) return n == 1 and L["1 item"] or HSQ.Util.Plural(n, L["1 item"], L["%d items"]) end
LootBrowser.ItemCount = itemCount

-- The line under a place's name: "Dungeon (level 17-26) - 8 bosses, 21 items", or
-- for a new Forever dungeon nobody here has looted in yet, where it is.
function LootBrowser.PlaceLine(inst)
  local kind = (inst.raid and L["Raid"] or L["Dungeon"]) .. LootBrowser.LevelText(inst)
  if inst.count == 0 and inst.forever then
    return kind .. " - " .. L["new in Forever"] .. (inst.zone and (" - " .. inst.zone) or "")
  end
  return kind .. " - " .. HSQ.Util.Plural(#inst.bosses, L["1 boss"], L["%d bosses"]) .. ", " .. itemCount(inst.count)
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
    return string.format(L["%d bosses"], d.n) .. (chance ~= "" and (" - " .. string.format(L["up to %s"], chance)) or "")
  end
  local boss = (d.boss and d.boss ~= Atlas.OTHER) and (d.bossLabel or d.boss) or ""
  return boss .. ((boss ~= "" and chance ~= "") and " - " or "") .. chance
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
  local boss = (d.boss and d.boss ~= Atlas.OTHER) and (d.bossLabel or d.boss) or ""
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
      search:ClearAllPoints()
      if several then search:SetPoint("LEFT", kind, "RIGHT", 14, 0) else search:SetPoint("LEFT", bar, "LEFT", 4, 0) end
    end
  end
  local hint = W.Text(search, L["Search all loot..."], "GameFontDisableSmall")
  hint:SetPoint("LEFT", 4, 0)
  search:SetScript("OnTextChanged", function(self)
    -- spaces around the words are not part of the search
    state.text = (self:GetText() or ""):match("^%s*(.-)%s*$") or ""
    hint:SetShown((self:GetText() or "") == "" and not self:HasFocus())
    LootBrowser:Refresh()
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
  end, function(r, b)
    r.name:SetText(b.label)
    local none = b.boss ~= nil and b.n == 0
    r.name:ClearAllPoints()
    if none then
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
      r.skull:SetShown(b.boss ~= nil and b.boss ~= Atlas.OTHER and b.boss ~= Atlas.DROPS)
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
      if not d or d.header or d.quest then return end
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
      if self.data and not self.data.header then LootBrowser.selected = self.data; LootBrowser:Pick() end
    end)
    r:SetScript("OnEnter", function(self) LootBrowser.ShowTooltip(self, self.data) end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  end, function(r, d)
    local isHead = d.header ~= nil
    for _, part in ipairs({ r.iconBorder, r.icon, r.name, r.kind, r.where, r.chance, r.tag }) do part:SetShown(not isHead) end
    for _, part in ipairs({ r.head, r.headCount, r.rule }) do part:SetShown(isHead) end
    r:EnableMouse(not isHead)
    if isHead then
      r.head:SetText(HSQ.Skin and HSQ.Skin.HeadingCase(d.header) or d.header)
      r.headCount:SetText(d.countText or itemCount(d.count or 0))
      r.check:Hide()
      r.sel:Hide()
      return
    end
    if d.quest then
      -- a quest of this place: its name, who is on it, and my own progress
      local q = d.quest
      local mine = q.mine
      r.icon:SetTexture((mine and mine.complete) and LootBrowser.QUEST_DONE_ICON or LootBrowser.QUEST_ICON)
      r.iconBorder:SetVertexColor(HSQ.Skin:Role("trimLine"))
      r.name:SetText(q.title)
      local hr, hg, hb = HSQ.Theme:Color("heading")
      if HSQ.Skin then hr, hg, hb = HSQ.Skin:Color(r, "heading") end
      r.name:SetTextColor(hr, hg, hb)
      r.kind:SetText(#q.who > 0 and HSQ.Quests.WhoText(q, 3) or L["Nobody in the guild is on it right now"])
      r.where:SetText(q.level and (L["Level"] .. " " .. q.level) or "")
      r.chance:SetText("")
      local tag = ""
      if mine and mine.complete then tag = L["Ready to hand in"]
      elseif mine and (mine.total or 0) > 0 then tag = string.format(L["You: %d of %d"], mine.done or 0, mine.total)
      elseif mine then tag = L["You are on it"] end
      r.tag:SetText(tag)
      r.check:Hide()
      r.sel:Hide()
      return
    end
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
  if self.state.text ~= "" and self.searchBox then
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
  local x = 0
  self.tabBar:SetShown(not hidden)
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  for _, b in ipairs(self.tabButtons) do
    local n = counts and counts[b.key]
    local text = L[b.label] .. (n and (" (" .. n .. ")") or "")
    b:SetText(text)
    local w = fitWidth(b, text, 70, 24)
    b:ClearAllPoints()
    b:SetPoint("LEFT", self.tabBar, "LEFT", x, 0)
    -- the Quests tab belongs to a place: gone in searches, the whole-game list and my lists
    local offered = not hidden and (b.key ~= "quests" or self.questsOffered == true)
    b:SetShown(offered)
    if offered then x = x + w + 4 end
    if skinned then b:SetStyle(b.key == self.state.tab and "gold" or "stone")
    elseif b.key == self.state.tab then b:LockHighlight() else b:UnlockHighlight() end
  end
  self.tabCounts = counts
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
  if s.inst == self.WORLD then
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
    self.itemsTitle:SetText(view and (view.title .. " - " .. (view.wish and itemCount(view.count)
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
    -- the place's quests, most carried first, under one line that sums them up
    counts = Atlas:KindCounts(s.inst, s.boss, loose)
    local quests = HSQ.Quests:ForPlace(s.inst)
    local _, carriers, online = HSQ.Quests:Counts(s.inst)
    rows = {}
    if #quests > 0 then
      rows[1] = { header = L["Quests the guild knows here"], count = #quests,
        countText = string.format(L["%d on them, %d online"], carriers, online) }
      for _, q in ipairs(quests) do rows[#rows + 1] = { quest = q, id = -q.id } end
    end
    counts.quests = #quests
    self.itemsTitle:SetText(Atlas:DisplayName(s.inst) .. " - " .. L["Quests"])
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
    self.itemsTitle:SetText(s.boss and (bossRow and bossName(bossRow) or s.boss) or (Atlas:DisplayName(s.inst) .. " - " .. L["All bosses"]))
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
  local emptyText, emptySketch
  if #rows > 0 then
    emptyText = ""
  elseif s.inst == self.WORLD and s.text == "" and not Atlas:World().has then
    emptyText = L["Install Hearthsquare Loot Data to see rare spawns and vendors in the open world."]
  elseif s.inst == self.WORLD and s.text == "" and (counts and counts.all or 0) == 0 then
    emptyText = L["Nothing known in this zone yet."]
  elseif brandNew then
    emptySketch = "journal"
    emptyText = here.forever and L["This dungeon is new in WoW: Forever. Its bosses and loot fill in here as you and your guildmates run it."]
      or L["Nothing in the Loot Atlas yet. Items appear here as you and your guildmates loot dungeons and raids."]
  elseif self:InQuests() then
    emptyText = L["No quests known here yet. They appear as you and your guildmates pick them up. Only guildmates who share their dungeon quests are shown."]
  elseif s.text ~= "" and stillNaming then
    -- a search by name finds an item of the whole game only once the game has named it
    local done, total = Atlas:WarmProgress()
    emptyText = string.format(L["The game is still naming the items: %d of %d. A search by name finds more in a moment."], done, total)
  elseif s.text == "" and Atlas:Instance(s.inst) and Atlas:Instance(s.inst).forever and Atlas:Instance(s.inst).count == 0 then
    emptyText = L["This dungeon is new in WoW: Forever. Its bosses and loot fill in here as you and your guildmates run it."]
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
