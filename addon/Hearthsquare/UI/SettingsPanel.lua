-- Settings, Ranks & Rights, and Storage pages.
-- Each page is built from the shared page parts: stat tiles on top where there
-- are numbers worth showing, cards below, and a layout() that runs again
-- whenever the window is resized.
local _, HSQ = ...
local MainWindow, W, L, Settings, Util = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Settings, HSQ.Util

local GAP, TILE_H = 10, 52
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

---------------------------------------------------------------------------
-- Small helpers shared by the three pages
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

-- Width and height of a page, or nil while it has no size yet.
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

local function clamp(v, low, high) return math.max(low, math.min(high, v)) end

-- Text color for a role ("text", "muted", "accent", "heading") on this frame's surface.
local function ink(parent, role)
  if HSQ.Skin then return HSQ.Skin:Color(parent, role) end
  return HSQ.Theme:Color(role)
end

-- A scrolling area whose scroll bar only shows while there is something to scroll.
local function quietScroll(parent)
  local scroll = W.Scroll(parent)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  return scroll
end

-- The light stripe on every second row of a list.
local function stripe(frame)
  if not (HSQ.Skin and HSQ.Skin:Enabled()) then return end
  if W.Hall() then W.Hall():RowLine(frame) return end
  local z = frame:CreateTexture(nil, "BACKGROUND")
  z:SetAllPoints()
  z:SetColorTexture(HSQ.Skin:Role("zebra"))
end

-- The band behind a table's column headings (the same look as the kit's tables).
local function headingBand(frame)
  if not (HSQ.Skin and HSQ.Skin:Enabled()) then return end
  local band = frame:CreateTexture(nil, "BACKGROUND")
  band:SetAllPoints()
  band:SetColorTexture(HSQ.Skin:Role("band"))
  local line = frame:CreateTexture(nil, "BORDER")
  line:SetHeight(1)
  line:SetPoint("BOTTOMLEFT"); line:SetPoint("BOTTOMRIGHT")
  line:SetColorTexture(HSQ.Skin:Role("rule"))
  Util.Crisp(line)
end

-- A stat tile that shows more on hover: set tile.tipTitle and tile.tipBody.
local function tileTip(tile)
  tile:EnableMouse(true)
  tile:SetScript("OnEnter", function(self)
    if not self.tipTitle then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(self.tipTitle, 1, 0.82, 0, 1, true)
    if self.tipBody and self.tipBody ~= "" then GameTooltip:AddLine(self.tipBody, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  tile:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return tile
end

-- A row of stat tiles across the top; long labels shrink a little before they are cut off.
local function layTiles(f, tiles, w)
  W.LayoutTiles(f, tiles, GAP, 0)
  local room = math.floor((w - GAP * (#tiles - 1)) / #tiles) - 58 -- beside the tile's icon
  for _, t in ipairs(tiles) do W.FitText(t.label, room, 8) end
end

---------------------------------------------------------------------------
-- Settings: search and reset on top, the categories on the left, the picked
-- category's settings on the right. Hover any setting for its description.
---------------------------------------------------------------------------
local CATEGORY_ICON = {
  all = { "book", "INV_Misc_Book_09" }, general = { "gear", "INV_Misc_Gear_01" },
  appearance = { "gem", "INV_Misc_Gem_01" }, loot = { "chest", "INV_Box_02" },
  notifications = { "bell", "INV_Misc_Bell_01" }, privacy = { "padlock", "INV_Misc_Key_14" },
  advanced = { "hammer", "INV_Misc_Wrench_01" }, help = { "book", "INV_Misc_Book_09" },
}
local function categoryIcon(id)
  local c = CATEGORY_ICON[id] or CATEGORY_ICON.general
  return icon(c[1], c[2])
end

-- A setting of type "button" (Help: "Reset tutorials", "All help") is a button that runs def.run.
local function settingButton(parent, def)
  local words = L[def.label]
  local b = W.Button(parent, words, 160, function() if def.run then HSQ.SafeCall(def.run) end end, "stone")
  local fs = b.GetFontString and b:GetFontString()
  local textW = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(textW) ~= "number" or textW <= 0 then textW = Util.Chars(words) * 7 end
  b:SetWidth(math.max(140, math.floor(textW + 30)))
  W.AttachHelp(b, words, L[def.help])
  function b.Refresh() end
  return b
end

local SETTING_H, SLIDER_H, GROUP_H = 30, 46, 26
local DROPDOWN_W = 170 -- the kit's dropdown beside a choice setting's name

local function settingsBuild(body)
  local f = CreateFrame("Frame", nil, body)
  f:SetAllPoints()
  local picked = "all" -- the category on show ("all" = every category under its own heading)
  local ready = false
  local viewW          -- the width the settings have, inside their card
  local shown = {}     -- the setting rows on show, top to bottom
  local lastView

  -- controls
  local search = W.SearchBox(f, 240, nil, function() if ready then body.Refresh() end end)
  search:SetPoint("TOPLEFT", 0, -16)
  W.Label(f, L["Search settings"], search)
  local reset = W.Button(f, L["Reset to defaults"], 150, function()
    W.Confirm("HSQ_RESET_SETTINGS", L["Put all Hearthsquare settings (in this profile) back to their defaults?"],
      function() Settings:ResetProfile() end)
  end, "stone")
  reset:SetPoint("TOPRIGHT", 0, -16)
  W.AttachHelp(reset, L["Reset to defaults"], L["Puts every setting in your current profile back to its default. Records and guild data are not touched."])

  -- the categories
  local catCard = W.Card(f, L["Categories"])
  local catList = W.RichList(catCard.body, 36)
  catList.rightWidth = 1 -- the count sits under the name, so the name gets the whole row
  catList:SetPoint("TOPLEFT", 0, 0)
  catList:SetPoint("BOTTOMRIGHT", 0, 12)

  -- the settings of the picked category (or what the search found)
  local setCard = W.Card(f, L["All settings"])
  setCard.title:SetPoint("RIGHT", setCard, "RIGHT", -14, 0)
  setCard.title:SetWordWrap(false)
  local scroll = quietScroll(setCard.body)
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  local child = scroll.child
  local empty = W.Text(setCard.body, "", "GameFontDisable", "CENTER")
  empty:SetPoint("TOP", setCard.body, "TOP", -BAR / 2, -40)
  empty:SetWordWrap(true)
  HSQ.Help:Anchor("settings.search", search)
  HSQ.Help:Anchor("settings.reset", reset)
  HSQ.Help:Anchor("settings.categories", catCard)
  HSQ.Help:Anchor("settings.list", setCard)

  -- every setting's control is made once, under its category
  local groups = {}
  for _, cat in ipairs(Settings:Categories()) do
    local g = { id = cat.id, label = L[cat.label], rows = {} }
    g.head = W.Text(child, g.label, "GameFontNormal")
    g.head:SetTextColor(ink(child, "heading"))
    g.rule = W.Divider(child)
    for _, def in ipairs(Settings:List(cat.id)) do
      local row = { def = def, control = def.type == "button" and settingButton(child, def) or W.SettingControl(child, def) }
      -- a setting may show something of its own under its control (the theme's preview card):
      -- def.below(parent) gives a frame with .height and :Refresh(); it belongs to the
      -- control, so it shows and hides with it
      if type(def.below) == "function" then row.below = def.below(row.control) end
      HSQ.Help:Anchor("setting." .. def.key, row.control, (def.type == nil or def.type == "check") and row.control.label or nil)
      g.rows[#g.rows + 1] = row
    end
    groups[#groups + 1] = g
  end

  -- Keep every setting inside the card: its name gets the room there is (a little
  -- smaller when it is long), and the dropdowns line up in one column.
  local function fit()
    if type(viewW) ~= "number" then return end
    -- one column for every dropdown: wide enough for the longest choice of any setting on show,
    -- as far as the row allows (the name keeps at least 90 pixels)
    local dropW = DROPDOWN_W
    for _, r in ipairs(shown) do
      if r.def.type == "choice" and r.control.NeededWidth then dropW = math.max(dropW, r.control:NeededWidth(DROPDOWN_W)) end
    end
    dropW = math.max(DROPDOWN_W, math.min(dropW, math.floor(viewW - 8 - 10 - 90 - 6)))
    for _, r in ipairs(shown) do
      local label = r.control.label
      local room
      if r.def.type == "choice" then
        room = clamp(viewW - 8 - 10 - dropW - 6, 90, 240)
        if r.control.drop then r.control.drop:SetWidth(dropW) end
        r.control:SetWidth(math.max(60, viewW - 8))
      elseif r.def.type == "range" then
        room = viewW - 16
        r.control:SetWidth(math.max(60, viewW - 8))
      else
        room = viewW - 4 - 26 - 4 - 6
      end
      if r.below then r.below:SetWidth(math.max(60, math.min(360, viewW - 16))) end
      if label then
        label:SetWidth(math.max(40, room))
        label:SetWordWrap(false)
        W.FitText(label, room, 10)
      end
    end
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    search:SetWidth(clamp(w - 150 - GAP, 160, 280))
    local top = 16 + 24 + GAP
    local lw = clamp(math.floor(w * 0.31), 180, 240)
    place(catCard, f, 0, top, lw, h - top)
    place(setCard, f, lw + GAP, top, w - lw - GAP, h - top)
    viewW = math.max(60, w - lw - GAP - 24 - BAR)
    child:SetWidth(viewW)
    empty:SetWidth(math.max(60, viewW - 20))
  end
  f:SetScript("OnSizeChanged", function() layout(); fit() end)

  local function choose(id)
    picked = id
    if Util.Trim(search:GetText() or "") ~= "" then search:SetText("") end
    search:ClearFocus()
    body.Refresh()
  end

  body.Choose = choose

  -- Bring one setting into view (the search in the title bar does) and mark it
  -- for a moment. Returns true when the setting is on show.
  local mark
  body.Show = function(key)
    for _, r in ipairs(shown) do
      if r.def.key == key then
        local viewH = scroll.GetHeight and scroll:GetHeight()
        local childH = child.GetHeight and child:GetHeight()
        local top = math.max(0, (r.y or 0) - 8)
        if type(viewH) == "number" and type(childH) == "number" and viewH > 0 then
          top = clamp(top, 0, math.max(0, childH - viewH))
        end
        scroll:SetVerticalScroll(top)
        if HSQ.Skin and HSQ.Skin:Enabled() then
          if not mark then
            mark = child:CreateTexture(nil, "BACKGROUND")
            mark:SetColorTexture(HSQ.Skin:Role("rowChosen"))
          end
          mark:ClearAllPoints()
          mark:SetPoint("TOPLEFT", r.control, "TOPLEFT", -4, 2)
          mark:SetPoint("RIGHT", child, "RIGHT", 0, 0)
          mark:SetHeight((r.def.type == "range") and SLIDER_H or SETTING_H)
          mark:Show()
          mark.turn = (mark.turn or 0) + 1
          local turn = mark.turn
          if C_Timer and C_Timer.After then
            C_Timer.After(3, function() if mark.turn == turn then mark:Hide() end end)
          end
        end
        if body.view then body.view.focus, body.view.scroll = key, top end
        return true
      end
    end
    return false
  end

  body.Refresh = function()
    layout()
    local query = Util.Trim(search:GetText() or "")
    local searching = query ~= ""
    local matches
    if searching then
      matches = {}
      for _, d in ipairs(Settings:Search(query)) do matches[d.key] = true end
    end
    -- a setting may carry def.visible(): a function that says whether this player sees it
    local function seen(r) return type(r.def.visible) ~= "function" or r.def.visible() and true or false end
    local function listed(r) return seen(r) and (not matches or matches[r.def.key]) end
    local known = picked == "all"
    for _, g in ipairs(groups) do if g.id == picked then known = true end end
    if not known then picked = "all" end

    -- the settings on show: one category, or every category under its own heading
    local headings = searching or picked == "all"
    local title = searching and L["Search results"] or L["All settings"]
    local y, total, found, keys = 4, 0, 0, {}
    shown = {}
    for _, g in ipairs(groups) do
      local mine = 0
      for _, r in ipairs(g.rows) do if listed(r) then mine = mine + 1 end end
      g.found, g.size = mine, 0
      for _, r in ipairs(g.rows) do if seen(r) then g.size = g.size + 1 end end
      total, found = total + g.size, found + mine
      local open = mine > 0 and (headings or picked == g.id)
      if picked == g.id and not searching then title = g.label end
      g.head:SetShown(open and headings)
      g.rule:SetShown(open and headings)
      if open and headings then
        g.head:ClearAllPoints()
        g.head:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y)
        g.rule:ClearAllPoints()
        g.rule:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(y + 18))
        g.rule:SetPoint("RIGHT", child, "RIGHT", 0, 0)
        y = y + GROUP_H
      end
      for _, r in ipairs(g.rows) do
        local c = r.control
        if open and listed(r) then
          c:ClearAllPoints()
          c:SetPoint("TOPLEFT", child, "TOPLEFT", 4, -y)
          c:Refresh()
          c:Show()
          r.y = y
          y = y + ((r.def.type == "range") and SLIDER_H or SETTING_H)
          if r.below then
            r.below:ClearAllPoints()
            r.below:SetPoint("TOPLEFT", child, "TOPLEFT", 8, -y)
            r.below:Refresh()
            y = y + r.below.height
          end
          shown[#shown + 1] = r
          keys[#keys + 1] = r.def.key
        else
          c:Hide()
        end
      end
      if open then y = y + 8 end
    end
    child:SetHeight(math.max(10, y))
    fit()
    setCard:SetTitle(title)
    empty:SetText(#shown > 0 and "" or (searching and L["No setting matches. Try another word."] or L["Nothing here yet."]))

    -- the categories, with how many settings each has (while searching: how many of them match)
    local function line(n, of)
      if searching then return string.format(L["%d of %d"], n, of) end
      return HSQ.Util.Plural(of, L["1 setting"], L["%d settings"])
    end
    local rows = { {
      id = "all", icon = categoryIcon("all"), title = L["All settings"], line = line(found, total),
      selected = not searching and picked == "all", onClick = function() choose("all") end,
    } }
    for _, g in ipairs(groups) do
      local id = g.id
      rows[#rows + 1] = {
        id = id, icon = categoryIcon(id), title = g.label, line = line(g.found, g.size),
        selected = not searching and picked == id, onClick = function() choose(id) end,
      }
    end
    catList:SetData(rows)

    -- a new view starts at its top
    local view = picked .. "\n" .. query
    if view ~= lastView then
      lastView = view
      scroll:SetVerticalScroll(0)
      if mark then mark:Hide() end
    end
    -- what is on show, for anything that wants to know (the tests do)
    body.view = { category = picked, query = query, title = title, keys = keys }
  end

  HSQ:On("SETTING_CHANGED", function() if body:IsVisible() then body.Refresh() end end)
  ready = true
end

-- Open Settings on one group (a category id such as "privacy") and, with a key,
-- scrolled to that setting.
function MainWindow:OpenSettings(category, key)
  -- About and Storage are pages of their own, next to Settings
  if category == "about" then self:Open("about") return end
  self:Open("settings")
  local page = self.pages and self.pages.settings
  local body = page and page.body
  if body and body.Choose and category then body.Choose(category) end
  if body and body.Show and key then body.Show(key) end
end

MainWindow:RegisterSection({
  id = "settings", order = 900, icon = "Interface\\Icons\\INV_Misc_Gear_01",
  label = "Settings", line = "Hover over any setting to see what it does",
  build = settingsBuild, onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- Ranks & Rights (Guild Master only): which ranks may do what.
---------------------------------------------------------------------------
local RIGHT_H, GROUP_ROW_H, HEAD_H = 28, 22, 22

-- The heading a right sits under, from the first part of its id.
local function rightGroup(id)
  local prefix = tostring(id):match("^([^%.]+)")
  if prefix == "officer" or prefix == "members" then return "members", L["Members"] end
  if prefix == "loot" or prefix == "points" then return "loot", L["Loot"] end
  if prefix == "events" or prefix == "news" or prefix == "store" or prefix == "town" then return "life", L["Guild life"] end
  return "other", L["Other"]
end

-- A tick box for the rights grid. In the Hearthsquare look an empty box is pale
-- parchment with a dark border, so it reads as something to tick (the game's own
-- dark box looked switched off); without the look, the game's own box.
local function rightsBox(parent)
  if not (HSQ.Skin and HSQ.Skin:Enabled()) then return CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate") end
  if W.Hall() then return W.CheckBox(parent) end
  local box = CreateFrame("CheckButton", nil, parent)
  local edge = box:CreateTexture(nil, "BACKGROUND")
  edge:SetAllPoints()
  edge:SetColorTexture(HSQ.Skin:Role("pageShade", 1))
  local face = box:CreateTexture(nil, "BORDER")
  face:SetPoint("TOPLEFT", 2, -2)
  face:SetPoint("BOTTOMRIGHT", -2, 2)
  face:SetColorTexture(HSQ.Skin:Role("tickBox"))
  local tick = HSQ.Skin:IconPath("check") or "Interface\\Buttons\\UI-CheckBox-Check"
  box:SetCheckedTexture(tick)
  local mark = box.GetCheckedTexture and box:GetCheckedTexture()
  if mark then mark:ClearAllPoints(); mark:SetPoint("TOPLEFT", 1, -1); mark:SetPoint("BOTTOMRIGHT", -1, 1) end
  box:SetHighlightTexture("Interface\\Buttons\\WHITE8X8")
  local hl = box.GetHighlightTexture and box:GetHighlightTexture()
  if hl then hl:SetVertexColor(HSQ.Skin:Role("wash", 0.30)) end
  return box
end

local function rightsBuild(body)
  local P = HSQ.Permissions
  local f = CreateFrame("Frame", nil, body)
  f:SetAllPoints()

  local tiles = {
    tileTip(W.StatTile(f, icon("crown", "INV_Crown_01"), L["Ranks"])),
    tileTip(W.StatTile(f, icon("key", "INV_Misc_Key_14"), L["Rights"])),
    tileTip(W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Ranks with rights"])),
    tileTip(W.StatTile(f, icon("shield", "INV_Shield_04"), L["Lowest rank"])),
  }
  tiles[1].tipTitle, tiles[1].tipBody = L["Ranks"], L["The ranks of the guild, the Guild Master's included."]
  tiles[2].tipTitle, tiles[2].tipBody = L["Rights"], L["Everything Hearthsquare lets a rank do. Changing rights is not counted: only the Guild Master can do that."]
  tiles[3].tipTitle, tiles[3].tipBody = L["Ranks with rights"], L["Ranks with at least one right ticked. The Guild Master's rank always counts: it has every right."]
  HSQ.Help:Anchor("rights.tiles", tiles[1], tiles[4])

  -- one card: the explanation, the rank names, then a row for each right
  local card = W.Card(f, L["What each rank may do"])
  local cb = card.body
  local intro = W.Text(cb, L["Tick what each rank may do. The Guild Master always has every right. Changes are checked by every member's addon against real guild ranks."], "GameFontHighlightSmall")
  intro:SetPoint("TOPLEFT", 0, 0)
  intro:SetWordWrap(true)
  intro:SetJustifyV("TOP")

  -- the rule, in one line under the table (see Permissions:RankHas: a rank has exactly what is ticked for it)
  local legend = W.Text(cb, L["Each rank has only the rights ticked in its own column. It does not get the rights of the ranks below it."], "GameFontDisableSmall")
  legend:SetPoint("BOTTOMLEFT", 0, 0)
  legend:SetPoint("BOTTOMRIGHT", 0, 0)
  legend:SetWordWrap(true)
  legend:SetJustifyV("BOTTOM")
  local LEGEND_H = 30

  local head = CreateFrame("Frame", nil, cb)
  HSQ.Help:Anchor("rights.head", head)
  headingBand(head)
  local corner = W.Text(head, L["Rights"], "GameFontNormalSmall")
  corner:SetPoint("LEFT", 6, 0)
  corner:SetWordWrap(false)
  local scroll = quietScroll(cb)
  HSQ.Help:Anchor("rights.grid", scroll)
  local child = scroll.child

  -- the lines of the grid, top to bottom: a small heading for each group, then its rights
  local lines, rightCount = {}, 0
  do
    local groups, byKey = {}, {}
    for _, right in ipairs(P.RIGHTS) do
      if right.id ~= "rights.edit" then
        local key, label = rightGroup(right.id)
        local g = byKey[key]
        if not g then
          g = { label = label, rights = {} }
          byKey[key] = g
          groups[#groups + 1] = g
        end
        g.rights[#g.rights + 1] = right
      end
    end
    for _, g in ipairs(groups) do
      local hf = CreateFrame("Frame", nil, child)
      local ht = W.Text(hf, g.label, "GameFontNormalSmall")
      ht:SetPoint("BOTTOMLEFT", 6, 4)
      ht:SetTextColor(ink(hf, "heading"))
      local rule = W.Divider(hf)
      rule:SetPoint("BOTTOMLEFT", 0, 0); rule:SetPoint("BOTTOMRIGHT", 0, 0)
      lines[#lines + 1] = { frame = hf, h = GROUP_ROW_H }
      for _, right in ipairs(g.rights) do
        rightCount = rightCount + 1
        local row = CreateFrame("Frame", nil, child)
        if rightCount % 2 == 0 then stripe(row) end
        row.label = W.Text(row, L[right.label], "GameFontHighlightSmall")
        row.label:SetPoint("LEFT", 6, 0)
        row.label:SetWordWrap(true)
        if row.label.SetMaxLines then row.label:SetMaxLines(2) end
        row:EnableMouse(true)
        W.AttachHelp(row, L[right.label], L[right.help])
        lines[#lines + 1] = { frame = row, h = RIGHT_H, right = right, label = row.label }
      end
    end
  end

  local editable = {}  -- [rank][right] = checkbutton
  local saved = {}     -- [rank][right] = is it ticked in the setup last loaded or saved?
  local heads = {}     -- the rank names above the columns
  local ranks, names = {}, {}
  local first, col = 190, 64
  local unsaved, saveBtn, saveBar, saveNote

  -- The numbers on the tiles and the "unsaved changes" line, from the boxes as they are ticked now.
  local function summary()
    local dirty, withRights, lowest = false, 0, 0
    for i, r in ipairs(ranks) do
      local has = 0
      for id, box in pairs(editable[r] or {}) do
        local on = box:GetChecked() and true or false
        if on then has = has + 1 end
        if on ~= (saved[r] and saved[r][id] or false) then dirty = true end
      end
      if has > 0 then withRights = withRights + 1 end
      if i == #ranks then lowest = has end
    end
    -- the Guild Master's rank counts too: it always has every right
    local gm = names[0] and 1 or 0
    tiles[1]:Set(#ranks + gm)
    tiles[2]:Set(rightCount)
    tiles[3]:Set(string.format(L["%d of %d"], withRights + gm, #ranks + gm))
    local last = ranks[#ranks]
    local lastName = last and (names[last] or string.format(L["Rank %d"], last))
    -- the label says what the number is; the rank's own name is in the tooltip
    if last then tiles[4]:Set(string.format(L["%d of %d"], lowest, rightCount), L["Lowest rank"])
    else tiles[4]:Set("-", L["Lowest rank"]) end
    tiles[4].tipTitle = last and (L["Lowest rank"] .. ": " .. lastName) or L["Lowest rank"]
    tiles[4].tipBody = last and string.format(L["%s has %d of the %d rights. New members start at this rank."], lastName, lowest, rightCount)
      or L["How many rights the lowest rank has. New members start at this rank."]
    unsaved:SetText(dirty and L["You have unsaved changes."] or "")
    if saveNote then saveNote:SetText(dirty and L["Ticks apply only after you save."] or "") end
    if saveBar then saveBar:SetShown(dirty) end
    if saveBtn then saveBtn:SetEnabledWhy(dirty, L["There are no changes to save."]) end
    body.dirty = dirty
  end

  local function headCell(i)
    local c = heads[i]
    if c then return c end
    c = CreateFrame("Frame", nil, head)
    c.text = W.Text(c, "", "GameFontNormalSmall", "CENTER")
    c.text:SetPoint("CENTER", 0, 0)
    c.text:SetWordWrap(false)
    c:EnableMouse(true)
    -- a long rank name is cut off in its column: the whole name is in the tooltip
    c:SetScript("OnEnter", function(self)
      if not self.full then return end
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(self.full, 1, 0.82, 0, 1, true)
      GameTooltip:AddLine(string.format(L["Rank %d"], self.rank), 1, 1, 1, true)
      GameTooltip:Show()
    end)
    c:SetScript("OnLeave", function() GameTooltip:Hide() end)
    heads[i] = c
    return c
  end

  local function checkBox(rank, right, row)
    editable[rank] = editable[rank] or {}
    local box = editable[rank][right.id]
    if box then return box end
    box = rightsBox(row)
    box:SetSize(24, 24)
    box.rank, box.right = rank, right.id
    saved[rank] = saved[rank] or {}
    saved[rank][right.id] = P:RankHas(rank, right.id)
    box:SetChecked(saved[rank][right.id])
    box:SetScript("OnClick", function(self)
      HSQ.PlaySound(self:GetChecked() and 856 or 857)
      summary()
    end)
    W.AttachHelp(box, L[right.label], L[right.help])
    editable[rank][right.id] = box
    return box
  end

  -- Sizes and places; the ticks stay as they are.
  local function layout()
    local w, h = size(f)
    if not w then return end
    layTiles(f, tiles, w)
    local top = TILE_H + GAP
    place(card, f, 0, top, w, h - top - GAP - 24)
    local bw = w - 24
    intro:SetWidth(math.max(40, bw))
    local ih = intro:GetStringHeight()
    if type(ih) ~= "number" or ih < 10 then ih = 28 end
    ih = math.min(ih, 64)
    -- share the width between the rank columns so all of them fit
    local gridW = math.max(120, bw - BAR)
    local n = math.max(1, #ranks)
    first = clamp(gridW - n * 64, 150, 230)
    col = clamp(math.floor((gridW - first) / n), 28, 110)
    place(head, cb, 0, ih + 8, gridW, HEAD_H)
    corner:SetWidth(first - 10)
    scroll:ClearAllPoints()
    scroll:SetPoint("TOPLEFT", cb, "TOPLEFT", 0, -(ih + 8 + HEAD_H))
    scroll:SetPoint("BOTTOMRIGHT", cb, "BOTTOMRIGHT", -BAR, LEGEND_H)
    child:SetWidth(gridW)

    for i, r in ipairs(ranks) do
      local c = headCell(i)
      c.rank, c.full = r, names[r]
      c.text:SetText(names[r])
      c.text:SetWidth(math.max(10, col - 4))
      W.FitText(c.text, col - 4, 9)
      place(c, head, first + (i - 1) * col, 0, col, HEAD_H)
      c:Show()
    end
    for i = #ranks + 1, #heads do heads[i]:Hide() end

    for _, perRank in pairs(editable) do for _, box in pairs(perRank) do box:Hide() end end
    local y = 0
    for _, line in ipairs(lines) do
      place(line.frame, child, 0, y, gridW, line.h)
      if line.right then
        line.label:SetSize(math.max(40, first - 12), line.h)
        for i, r in ipairs(ranks) do
          local box = checkBox(r, line.right, line.frame)
          box:ClearAllPoints()
          box:SetPoint("LEFT", line.frame, "LEFT", first + (i - 1) * col + math.floor((col - 24) / 2), 0)
          box:Show()
        end
      end
      y = y + line.h
    end
    child:SetHeight(math.max(10, y))
  end
  f:SetScript("OnSizeChanged", layout)

  local save = W.Button(f, L["Save rights"], 140, function()
    local cfg = {}
    for r, perRank in pairs(editable) do
      if perRank and next(perRank) then
        cfg[r] = {}
        for id, box in pairs(perRank) do if box:IsShown() and box:GetChecked() then cfg[r][id] = true end end
      end
    end
    local ok, why = HSQ.Ledger:Add("rights", cfg)
    if ok then
      HSQ:Print(L["Rights saved and shared with the guild."])
      -- what is ticked is the saved setup now (it comes into force a moment later)
      for _, r in ipairs(ranks) do
        for id, box in pairs(editable[r] or {}) do saved[r][id] = box:GetChecked() and true or false end
      end
    else
      HSQ:Print(L["Couldn't save rights: "] .. tostring(why))
    end
    summary()
  end, "crimson")
  save:SetPoint("BOTTOMLEFT", 0, 0)
  saveBtn = save
  -- the Save bar: a gold strip behind the button and the line next to it, while there is something to save
  saveBar = f:CreateTexture(nil, "BACKGROUND")
  saveBar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -4, -3)
  saveBar:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 4, -3)
  saveBar:SetHeight(32)
  saveBar:SetColorTexture(HSQ.Skin:Role("wash", 0.22))
  saveBar:Hide()
  HSQ.Help:Anchor("rights.save", save)
  W.AttachHelp(save, L["Save rights"], L["Saves this setup as a permanent record and shares it with every member's addon."])
  unsaved = W.Text(f, "", "GameFontNormal")
  unsaved:SetPoint("LEFT", save, "RIGHT", 12, 0)
  unsaved:SetPoint("RIGHT", f, "RIGHT", -230, 0)
  unsaved:SetWordWrap(false)
  saveNote = W.Text(f, "", "GameFontDisableSmall", "RIGHT")
  saveNote:SetPoint("RIGHT", f, "RIGHT", -4, 0)
  saveNote:SetPoint("BOTTOM", f, "BOTTOM", 0, 6)
  saveNote:SetWidth(220)
  saveNote:SetWordWrap(false)

  -- Show the setup that is in force: the guild's ranks, each box as it was last saved.
  body.Refresh = function()
    names = HSQ.Members:RankNames()
    ranks = {}
    for r in pairs(names) do if r >= 1 then ranks[#ranks + 1] = r end end
    table.sort(ranks)
    layout()
    for _, r in ipairs(ranks) do
      for id, box in pairs(editable[r] or {}) do
        saved[r][id] = P:RankHas(r, id)
        box:SetChecked(saved[r][id])
      end
    end
    summary()
  end
  HSQ:On("RIGHTS_CHANGED", function() if body:IsVisible() then body.Refresh() end end)
end

MainWindow:RegisterSection({
  id = "rights", order = 910, icon = "Interface\\Icons\\INV_Misc_Key_14", right = "rights.edit",
  label = "Ranks & Rights", line = "Which ranks may do what (Guild Master only)",
  build = rightsBuild, onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- Storage & performance
---------------------------------------------------------------------------
local STORE_ROW_H = 32
local PERF_ROW_H = 36
local CLEAR_W, SIZE_W = 72, 70

local function storageBuild(body)
  local f = CreateFrame("Frame", nil, body)
  f:SetAllPoints()

  local tiles = {
    W.StatTile(f, icon("gear", "INV_Misc_Gear_01"), L["Memory in use"]),
    W.StatTile(f, icon("chest", "INV_Box_02"), L["Saved data"]),
    W.StatTile(f, icon("book", "INV_Misc_Book_09"), L["Sections"]),
    tileTip(W.StatTile(f, icon("crate", "INV_Crate_01"), L["Biggest section"])),
  }

  -- a row for each kind of saved data: name, its share of the total, its size, Clear
  local card = W.Card(f, L["What takes the space"])
  local scroll = quietScroll(card.body)
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  local child = scroll.child
  local rows, count = {}, 0
  local rowW

  -- what Hearthsquare has been doing (the same numbers as "/hsq perf")
  local perfCard = W.Card(f, L["Performance report"])
  local perfList = W.RichList(perfCard.body, PERF_ROW_H)
  perfList.rightWidth = 1
  perfList:SetAllPoints()
  local perfRows = 3
  HSQ.Help:Anchor("storage.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("storage.list", card)
  HSQ.Help:Anchor("storage.perf", perfCard)

  local refresh

  local function row(i)
    local r = rows[i]
    if r then return r end
    r = CreateFrame("Frame", nil, child)
    if i % 2 == 0 then stripe(r) end
    r.name = W.Text(r, "", "GameFontNormal")
    r.name:SetPoint("LEFT", 6, 0)
    r.name:SetWordWrap(false)
    -- under the name of a section that can be cleared: who the clearing touches
    r.scope = W.Text(r, "", "GameFontDisableSmall")
    r.scope:SetWordWrap(false)
    r.meter = W.Meter(r, 120, 14)
    r.clear = W.Button(r, L["Clear"], CLEAR_W, function()
      local s = r.info
      if not (s and s.clear) then return end
      W.Confirm("HSQ_CLEAR_" .. s.id, string.format(L["Clear %s? It will fill in again over time."], s.label), function()
        s.clear()
        refresh()
      end)
    end, "stone")
    r.clear:SetPoint("RIGHT", -4, 0)
    if i == 1 then HSQ.Help:Anchor("storage.clear", r.clear) end
    r.size = W.Text(r, "", "GameFontHighlight", "RIGHT")
    r.size:SetPoint("RIGHT", r, "RIGHT", -(4 + CLEAR_W + 8), 0)
    r.size:SetWidth(SIZE_W)
    r.size:SetWordWrap(false)
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self)
      if not self.info then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.info.label, 1, 0.82, 0, 1, true)
      GameTooltip:AddLine(self.info.help, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    rows[i] = r
    return r
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    layTiles(f, tiles, w)
    local top = TILE_H + GAP
    -- the first card is as tall as its rows (and scrolls when the page is too small
    -- for them); the report below takes the rest
    local perfMin = 46 + math.min(perfRows, 3) * PERF_ROW_H -- (more rows scroll)
    local wanted = 46 + count * STORE_ROW_H + 4
    local cardH = clamp(h - top - GAP - perfMin, 46 + 2 * STORE_ROW_H, math.max(46 + 2 * STORE_ROW_H, wanted))
    place(card, f, 0, top, w, cardH)
    place(perfCard, f, 0, top + cardH + GAP, w, math.max(perfMin, h - top - cardH - GAP))
    rowW = math.max(200, w - 24 - BAR)
    child:SetSize(rowW, math.max(10, count * STORE_ROW_H))
    local nameW = clamp(math.floor(rowW * 0.38), 150, 300)
    local meterX = 6 + nameW + 8
    local meterW = math.max(20, rowW - meterX - (4 + CLEAR_W + 8 + SIZE_W + 8))
    for i = 1, count do
      local r = rows[i]
      place(r, child, 0, (i - 1) * STORE_ROW_H, rowW, STORE_ROW_H)
      r.name:SetWidth(nameW)
      W.FitText(r.name, nameW, 10)
      r.meter:ClearAllPoints()
      r.meter:SetPoint("LEFT", r, "LEFT", meterX, 0)
      r.meter:SetSize(meterW, 14)
    end
  end
  f:SetScript("OnSizeChanged", layout)

  refresh = function()
    local Perf = HSQ.Perf
    local sections, total = Perf:Storage()
    local kb = Perf:MemoryKB()

    -- what Hearthsquare has been doing
    local Comm = HSQ.Comm
    local s = Comm.stats
    local chains, entries = HSQ.Ledger:Stats()
    local report = {
      { icon = icon("envelope", "INV_Letter_15"), title = L["Messages"],
        line = s.sent .. " " .. L["sent"] .. DOT .. s.received .. " " .. L["received"] .. DOT
          .. s.throttled .. " " .. L["slowed by the game"] .. DOT .. Comm:QueueLength() .. " " .. L["waiting"] },
      { icon = icon("scroll", "INV_Misc_Note_01"), title = L["Records"],
        line = string.format(L["%d records from %d members"], entries, chains) },
    }
    -- the last minute, so the Guild data setting can rest on numbers
    local recv, sent, ms = Perf:Minute()
    local costly = table.concat(Perf:MinuteLines(6), "\n")
    report[#report + 1] = { icon = icon("envelope", "INV_Letter_15"), title = L["Messages a minute"],
      line = recv .. " " .. L["received"] .. DOT .. sent .. " " .. L["sent"],
      tooltip = { title = L["Messages a minute"], body = costly ~= "" and costly or L["Nothing in the last minute."] } }
    report[#report + 1] = { icon = icon("hourglass", "INV_Misc_PocketWatch_01"), title = L["Time used in the last minute"],
      line = string.format("%.0f ms", ms),
      tooltip = { title = L["Time used in the last minute"], body = costly ~= "" and costly or L["Nothing in the last minute."] } }
    if Perf.lastOpenMs then
      report[#report + 1] = { icon = icon("hourglass", "INV_Misc_PocketWatch_01"), title = L["Window last opened in"],
        line = string.format("%.1f ms", Perf.lastOpenMs) }
    end
    perfRows = #report

    count = #sections
    for i = 1, count do row(i) end
    layout()
    perfList:SetData(report)

    local biggest
    local clearAnchored = false
    for i, sec in ipairs(sections) do
      local r = rows[i]
      r.info = sec
      r.name:SetText(sec.label)
      r.name:ClearAllPoints()
      r.scope:ClearAllPoints()
      if sec.clear then
        r.name:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -4)
        r.scope:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -18)
        r.scope:SetText(sec.scope == "guild" and L["For the whole guild"] or L["Only on this computer"])
        r.scope:Show()
      else
        r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
        r.scope:SetText("")
        r.scope:Hide()
      end
      r.size:SetText(Util.FormatBytes(sec.bytes))
      local share = total > 0 and sec.bytes / total or 0
      r.meter:Set(share, string.format(L["%d%%"], math.floor(share * 100 + 0.5)))
      r.clear:SetShown(sec.clear ~= nil)
      -- the tutorial points at the first Clear button that is there
      if sec.clear and not clearAnchored then
        clearAnchored = true
        HSQ.Help:Anchor("storage.clear", r.clear)
      end
      r:Show()
      if not biggest or sec.bytes > biggest.bytes then biggest = sec end
    end
    for i = count + 1, #rows do rows[i]:Hide() end

    tiles[1]:Set(kb and Util.FormatBytes(kb * 1024) or "?")
    tiles[2]:Set(Util.FormatBytes(total))
    tiles[3]:Set(count)
    tiles[4]:Set(biggest and Util.FormatBytes(biggest.bytes) or "-")
    tiles[4].tipTitle = biggest and biggest.label or nil
    tiles[4].tipBody = biggest and biggest.help or nil
  end
  body.Refresh = refresh
end

MainWindow:RegisterSection({
  id = "storage", order = 920, icon = "Interface\\Icons\\INV_Misc_Bag_10",
  label = "Storage", line = "How much memory and disk space Hearthsquare uses",
  build = storageBuild, onShow = function(body) body.Refresh() end,
})

---------------------------------------------------------------------------
-- About: what Hearthsquare is, its licence, where its data and art come from
---------------------------------------------------------------------------
local ABOUT_HEAD_H = 84
local CMANGOS_URL = "https://github.com/cmangos/classic-db"

local function lootDataInstalled()
  HSQ.Items.LootData()
  local data = _G.HearthsquareLootData
  return type(data) == "table" and type(data.instances) == "table"
end
local FOREVERDB_URL = "https://foreverdb.net"

-- The blocks of the page, top to bottom: a heading, a paragraph, or a line of
-- text the player can select and copy.
local function aboutBlocks()
  local blocks = {
    { "head", L["Licence"] },
    { "text", L["Hearthsquare is free and open source, under the GNU General Public License v3. The code is in the download, and a changed version must stay open and carry another name."] },
    { "head", L["Data sources"] },
    { "text", L["The loot tables come from the CMaNGOS Classic DB (GPL v3), a community recreation of the vanilla world. It is built into the separate Hearthsquare Loot Data add-on, and it may not match WoW: Forever exactly."] },
    { "copy", CMANGOS_URL },
    -- ForeverDB's licence asks for this line, with the link, where the credits are listed
    { "text", L["What ForeverDB.net's players saw in WoW: Forever is in the same add-on (GPL v3 with attribution): the loot of the new dungeons, new drops on older bosses, and in the open world the drops, vendors and rare spawns."] },
    { "text", HSQ.Atlas.FOREVER_CREDIT },
    { "copy", FOREVERDB_URL },
    { "text", L["The bosses and items of new dungeons nobody has looted yet are the game's own item data, read from EverlookDB."] },
    { "text", HSQ.Atlas.EVERLOOK_CREDIT },
    { "copy", "https://everlookdb.com" },
    -- the Quests tab: its list, rewards and givers come from EverlookDB; the givers of the new dungeons from two player projects
    { "text", L["The dungeon quests in the Loot Atlas (which quests a dungeon has, their rewards and who gives them) are read from EverlookDB. Who gives the quests of the new dungeons was collected by players for the EG Link and AllTheThings projects. The objectives of the older quests come from the CMaNGOS Classic DB."] },
  }
  if lootDataInstalled() then
    blocks[#blocks + 1] = { "text", L["The Hearthsquare Loot Data add-on is installed."] }
  else
    blocks[#blocks + 1] = { "text", L["The optional Hearthsquare Loot Data add-on is not installed. Hearthsquare works without it, but the Loot Atlas does not start out complete."] }
  end
  blocks[#blocks + 1] = { "text", L["Item, map, recipe and calendar facts come from the game itself while it runs."] }
  blocks[#blocks + 1] = { "head", L["Made with"] }
  blocks[#blocks + 1] = { "text", L["All of the code is original, with no third-party libraries. The art was made for Hearthsquare from the creative director's direction, generated with Higgsfield. Other pictures and sounds are World of Warcraft's own, used from the game and never copied."] }
  blocks[#blocks + 1] = { "head", L["Thanks"] }
  blocks[#blocks + 1] = { "text", L["Thanks to the CMaNGOS contributors and to ForeverDB.net and its players, whose work the loot tables are built from, and to everyone in the guild who tested. Corrections to the translations from native speakers are welcome. World of Warcraft belongs to Blizzard Entertainment."] }
  return blocks
end

local function aboutBuild(body)
  local f = CreateFrame("Frame", nil, body)
  f:SetAllPoints()

  -- the top card: the crest, the name, the version and one line on what it is
  local head = W.Card(f)
  local crest = head:CreateTexture(nil, "ARTWORK")
  crest:SetSize(56, 56)
  crest:SetPoint("LEFT", 16, 0)
  local crestPath = HSQ.Skin and HSQ.Skin:Path("crest")
  crest:SetTexture(crestPath or icon("hearth", "INV_Misc_Book_09"))
  local name = W.Text(head, "Hearthsquare", "GameFontNormalLarge", nil, true)
  name:SetTextColor(ink(head, "heading"))
  name:SetPoint("TOPLEFT", crest, "TOPRIGHT", 14, -4)
  local version = W.Text(head, "", "GameFontHighlight")
  version:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
  local what = W.Text(head, L["A guild addon for WoW: Forever: roster, loot, raids and the life of your guild in one window."], "GameFontHighlightSmall")
  what:SetPoint("TOPLEFT", version, "BOTTOMLEFT", 0, -4)
  what:SetPoint("RIGHT", head, "RIGHT", -170, 0)
  what:SetWordWrap(true)
  what:SetJustifyV("TOP")
  -- a report to copy into a bug report (Core/Support.lua): no names in it
  local supportBtn = W.Button(head, L["Support report"], 140, function()
    if HSQ.Support and HSQ.Support.Show then HSQ.Support:Show() end
  end, "stone")
  supportBtn:SetPoint("TOPRIGHT", head, "TOPRIGHT", -16, -14)
  body.supportBtn = supportBtn

  -- the credits card, scrolling when the window is small
  local card = W.Card(f, L["Credits"])
  local scroll = quietScroll(card.body)
  scroll:SetPoint("TOPLEFT", 0, 0)
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  local child = scroll.child
  HSQ.Help:Anchor("about.head", head)
  HSQ.Help:Anchor("about.list", card)

  local items = {} -- { kind, frame } for the blocks on show
  local rowW = 400

  local function textHeight(fs, words)
    local h = fs.GetStringHeight and fs:GetStringHeight()
    if type(h) == "number" and h > 0 then return math.ceil(h) end
    return math.max(1, math.ceil(Util.Chars(words) * 7 / math.max(60, rowW - 4))) * 14
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    place(head, f, 0, 0, w, ABOUT_HEAD_H)
    place(card, f, 0, ABOUT_HEAD_H + GAP, w, h - ABOUT_HEAD_H - GAP)
    rowW = math.max(200, w - 24 - BAR)
    local y = 4
    for _, it in ipairs(items) do
      local fr = it.frame
      fr:ClearAllPoints()
      if it.kind == "head" then
        y = y + 6
        fr:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y)
        y = y + 24
      elseif it.kind == "copy" then
        fr:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y)
        fr:SetWidth(math.min(rowW - 6, 380))
        y = y + 30
      else
        fr:SetPoint("TOPLEFT", child, "TOPLEFT", 2, -y)
        fr:SetWidth(rowW - 6)
        y = y + textHeight(fr, it.words) + 8
      end
    end
    child:SetSize(rowW, math.max(10, y + 4))
  end
  f:SetScript("OnSizeChanged", layout)

  body.Refresh = function()
    version:SetText(string.format(L["Version %s"], tostring(HSQ.version)))
    for _, it in ipairs(items) do it.frame:Hide() end
    items = {}
    body.blocks = aboutBlocks()
    local pool = body.pool or { head = {}, text = {}, copy = {} }
    body.pool = pool
    local used = { head = 0, text = 0, copy = 0 }
    for _, b in ipairs(body.blocks) do
      local kind, words = b[1], b[2]
      used[kind] = used[kind] + 1
      local fr = pool[kind][used[kind]]
      if not fr then
        if kind == "head" then
          fr = W.Text(child, "", "GameFontNormal")
          fr:SetTextColor(ink(child, "heading"))
        elseif kind == "copy" then
          fr = W.EditBox(child, 380)
          fr:HookScript("OnEditFocusGained", function(box) if box.HighlightText then box:HighlightText() end end)
          fr:SetScript("OnTextChanged", function(box)
            if box.keep and box:GetText() ~= box.keep then box:SetText(box.keep) end
          end)
        else
          fr = W.Text(child, "", "GameFontHighlight")
          fr:SetWordWrap(true)
          fr:SetJustifyV("TOP")
        end
        pool[kind][used[kind]] = fr
      end
      if kind == "copy" then
        fr.keep = words
        fr:SetText(words)
        if fr.SetCursorPosition then fr:SetCursorPosition(0) end
      else
        fr:SetText(words)
      end
      fr:Show()
      items[#items + 1] = { kind = kind, frame = fr, words = words }
    end
    for kind, list in pairs(pool) do
      for i = used[kind] + 1, #list do list[i]:Hide() end
    end
    layout()
  end
end

MainWindow:RegisterSection({
  id = "about", order = 930, icon = ICONS .. "INV_Misc_Book_09",
  label = "About", line = "Version, licence and credits",
  build = aboutBuild, onShow = function(body) body.Refresh() end,
})

HSQ:RegisterSlash("about", function() MainWindow:OpenSettings("about") end, L["version, licence and credits"])
