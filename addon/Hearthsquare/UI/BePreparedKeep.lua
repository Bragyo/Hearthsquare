-- Be Prepared sub-tab "Keep on me" (the shell is UI/BePrepared.lua): the
-- consumables I like to carry for dungeons, how many I want of each, what I
-- carry now, and the reminders. Everything comes from Raid/Keep.lua.
local _, HSQ = ...
local Page = HSQ:NewModule("BePreparedKeep")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local GAP, TILE_H = 10, 52
local DOT = "  \194\183  "
local GREY = { 0.55, 0.55, 0.55 } -- fixed color: grey for a line that is stocked, as in the game
local WHITE = { 1, 1, 1 } -- common items: the page's normal ink (the skin turns white into ink)
local CHECK_H = 20 -- one reminder check box with its words
-- the form card's height: its title (36) and bottom (10), then the item box with
-- its label (38), the counts (42), the buttons (27), the note (20) and three check boxes
local FORM_H = 46 + 38 + 42 + 27 + 20 + 3 * CHECK_H

local frames = {} -- the built tab (one), refreshed when the list or a count changes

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

local function qualityColor(id)
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.NameOf) then return nil end
  local ok, _, quality = pcall(Atlas.NameOf, id, true)
  local c = ok and quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
  return nil
end

-- The item's link when the game has it, else its item number (for the item box).
local function linkOrNumber(id)
  local d = HSQ.Items and HSQ.Items.Describe and HSQ.Items.Describe(id)
  if d and type(d.link) == "string" and not Util.IsSecret(d.link) then return d.link end
  return tostring(id)
end

local function readItem(text)
  local S = HSQ.Supplies
  if S and S.ReadItem then return S.ReadItem(text) end
  return nil
end

-- A whole number typed in a box, or nil.
local function number(box)
  local n = tonumber(box:GetText() or "")
  if not n then return nil end
  return math.floor(n)
end

-- A small check box with its words to the right. onChange(true or false).
local function checkBox(parent, text, onChange)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetSize(22, 22)
  cb.label = W.Text(cb, text, "GameFontHighlightSmall")
  cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 1)
  cb:SetHitRectInsets(0, -200, 0, 0)
  cb:SetScript("OnClick", function(self)
    local on = self:GetChecked() and true or false
    if PlaySound then pcall(PlaySound, on and 856 or 857) end
    onChange(on)
  end)
  return cb
end

-- One row of the list.
local function keepRow(r, picked, onClick, menu)
  local parts = {}
  if r.known then
    parts[1] = string.format(L["In your bags: %d"], r.have)
    parts[2] = string.format(L["In your bank: %d"], r.bank)
  else
    parts[1] = L["The game hides your bags here."]
  end
  if r.low then parts[#parts + 1] = string.format(L["Remind below %d"], r.low) end
  local right = r.known and string.format("%d / %d", r.have, r.wanted) or string.format("? / %d", r.wanted)
  local row = { row = r, id = r.id, icon = HSQ.Keep.ItemIcon(r.id), link = "item:" .. r.id, right = right,
    color = r.short and (qualityColor(r.id) or WHITE) or GREY, selected = picked == r.id, onClick = onClick, menu = menu }
  row.title = r.name
  row.line = table.concat(parts, DOT)
  return row
end

---------------------------------------------------------------------------
-- The sub-tab
---------------------------------------------------------------------------
local function keepTab(f)
  local Keep = HSQ.Keep
  f.keep = {}
  local tiles = {
    W.StatTile(f, "check", L["Stocked"]),
    W.StatTile(f, "star", L["Running low"]),
    W.StatTile(f, "chest", L["Out"]),
  }
  HSQ.Help:Anchor("prep.keep.tiles", tiles[1], tiles[#tiles])

  local listCard = W.Card(f, L["Keep on me"])
  HSQ.Help:Anchor("prep.keep.list", listCard)
  local list = W.RichList(listCard.body, 36)
  list.rightWidth = 80
  list.emptyText = L["Nothing here yet. Add what you like to have on you: potions, bandages, food."]
  fill(list, listCard.body, 36)
  -- the window to pick consumables from: a click there adds a line here
  local browse = W.Button(listCard.body, L["Browse consumables"], 180, function()
    if not HSQ.SupplyPicker then return end
    HSQ.SupplyPicker:Open({
      title = L["Add to Keep on me"],
      list = function()
        local on = {}
        for _, r in ipairs(Keep:Lines()) do on[r.id] = true end
        return on
      end,
      add = function(id, count) return Keep:Set(id, count) end,
    })
  end, "crimson")
  browse:SetPoint("BOTTOMLEFT", listCard.body, "BOTTOMLEFT", 0, 2)
  W.AttachHelp(browse, L["Browse consumables"], L["Opens a list of consumables by kind, with a search box. Click an item to add it. Click as many as you like."])
  f.keep.browse = browse

  local formCard = W.Card(f, L["Add or change a line"])
  HSQ.Help:Anchor("prep.keep.form", formCard)
  local fb = formCard.body
  local itemBox = W.LinkBox(fb, 200)
  itemBox:SetPoint("TOPLEFT", 0, -16)
  itemBox:SetPoint("RIGHT", fb, "RIGHT", 0, 0)
  if itemBox.SetMaxBytes then itemBox:SetMaxBytes(200) end
  W.Label(fb, L["Item (link or number)"], itemBox)
  W.AttachHelp(itemBox, L["Item (link or number)"], L["Shift-click an item into this box, paste its link, or type its item number."])
  local countBox = W.EditBox(fb, 70)
  countBox:SetNumeric(true)
  countBox:SetMaxLetters(4)
  countBox:SetPoint("TOPLEFT", itemBox, "BOTTOMLEFT", 0, -20)
  W.Label(fb, L["Keep this many"], countBox)
  local lowBox = W.EditBox(fb, 70)
  lowBox:SetNumeric(true)
  lowBox:SetMaxLetters(4)
  lowBox:SetPoint("LEFT", countBox, "RIGHT", 24, 0)
  W.Label(fb, L["Remind me below"], lowBox)
  W.AttachHelp(lowBox, L["Remind me below"], L["Leave it empty to be reminded as soon as you have fewer than you keep."])
  itemBox:SetScript("OnTabPressed", function() countBox:SetFocus() end)
  countBox:SetScript("OnTabPressed", function() lowBox:SetFocus() end)
  lowBox:SetScript("OnTabPressed", function() itemBox:SetFocus() end)

  local note = wrapped(fb, "GameFontDisableSmall")
  if note.SetMaxLines then note:SetMaxLines(1) end
  local picked
  local function say(text) note:SetText(text or "") end

  local save = W.Button(fb, L["Save line"], 96, function()
    local id = readItem(itemBox:GetText())
    if not id then say(L["Type an item number, or shift-click an item into the box."]) return end
    local wanted = number(countBox)
    if not wanted then say(L["Type a count from 1 to 9999."]) return end
    local low = number(lowBox)
    local ok, why = Keep:Set(id, wanted, low)
    if not ok then say(why) return end
    picked = id
    say(L["Saved."])
    f:Refresh()
  end, "crimson")
  save:SetPoint("TOPLEFT", countBox, "BOTTOMLEFT", 0, -5)
  W.AttachHelp(save, L["Save line"], L["Adds the item to your list, or changes how many you keep."])
  local off = W.Button(fb, L["Take off"], 90, function()
    if not picked then say(L["Pick a line first."]) return end
    if not Keep:Remove(picked) then return end
    picked = nil
    itemBox:SetText(""); countBox:SetText(""); lowBox:SetText("")
    say(L["Taken off your list."])
    f:Refresh()
  end, "stone")
  off:SetPoint("LEFT", save, "RIGHT", 8, 0)
  W.AttachHelp(off, L["Take off"], L["Takes the picked line off your list."])
  note:SetPoint("TOPLEFT", save, "BOTTOMLEFT", 0, -4)
  note:SetPoint("RIGHT", fb, "RIGHT", 0, 0)

  -- the reminders, under the form
  local WORDS = {
    login = L["Remind me when I log in"],
    dungeon = L["Remind me when I enter a dungeon"],
    low = L["Remind me when something runs low"],
  }
  local checks = {}
  local last
  for i, key in ipairs(Keep.REMIND_KEYS) do
    local cb = checkBox(fb, WORDS[key], function(on) Keep:SetRemind(key, on) end)
    if i == 1 then
      cb:SetPoint("TOPLEFT", save, "BOTTOMLEFT", -2, -20) -- under the one line of the note
    else
      cb:SetPoint("TOPLEFT", last, "TOPLEFT", 0, -CHECK_H)
    end
    checks[key] = cb
    last = cb
  end
  HSQ.Help:Anchor("prep.keep.remind", checks.login, checks.low)

  local function find(id)
    for _, r in ipairs(Keep:Lines()) do if r.id == id then return r end end
    return nil
  end

  local function pick(row)
    picked = row.id
    local r = find(picked)
    if r then
      itemBox:SetText(linkOrNumber(r.id))
      countBox:SetText(tostring(r.wanted))
      lowBox:SetText(r.low and tostring(r.low) or "")
    end
    say("")
    f:Refresh()
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    W.LayoutTiles(f, tiles, GAP, 0)
    local top = TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.56)
    place(listCard, f, 0, top, leftW, rest)
    place(formCard, f, leftW + GAP, top, w - leftW - GAP, rest)
    fitEmpty(list, leftW - 24)
    f.keep.leftW, f.keep.rightW, f.keep.rest = leftW, w - leftW - GAP, rest
    f.keep.fits = rest >= FORM_H
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local rows = Keep:Lines()
    local data = {}
    local stocked, low, out = 0, 0, 0
    local found = false
    for _, r in ipairs(rows) do
      if r.short then
        if r.have == 0 then out = out + 1 else low = low + 1 end
      else
        stocked = stocked + 1
      end
      if r.id == picked then found = true end
      -- a right-click changes the line there and then
      local id, name, below = r.id, r.name, r.low
      data[#data + 1] = keepRow(r, picked, pick, {
        { label = L["Change count"], onPick = function()
          W.AskCount(string.format(L["How many %s do you keep on you?"], name), r.wanted, function(n)
            local ok, why = Keep:Set(id, n, below)
            say(ok and L["Saved."] or why)
            f:Refresh()
          end)
        end },
        { label = L["Take off my list"], onPick = function()
          if Keep:Remove(id) then say(L["Taken off your list."]) end
          f:Refresh()
        end },
      })
    end
    if picked and not found then picked = nil end
    list:SetData(data)
    fitEmpty(list, list:GetWidth())
    tiles[1]:Set(stocked)
    tiles[2]:Set(low)
    tiles[3]:Set(out)
    for key, cb in pairs(checks) do cb:SetChecked(Keep:Reminds(key)) end
    f.keep.list, f.keep.picked, f.keep.checks = list, picked, checks
    f.keep.boxes = { item = itemBox, count = countBox, low = lowBox }
    f.keep.note, f.keep.save, f.keep.off = note, save, off
    f.keep.tiles = { stocked, low, out }
  end

  frames[#frames + 1] = f
end
Page.Build = keepTab

---------------------------------------------------------------------------
-- The sub-tab joins the shell; it follows the list and what I carry
---------------------------------------------------------------------------
HSQ:On("KEEP_CHANGED", function()
  for _, f in ipairs(frames) do
    if f:IsVisible() and type(f.Refresh) == "function" then HSQ.SafeCall(f.Refresh, f) end
  end
end)

local Shell = HSQ.BePrepared
if Shell and Shell.RegisterTab then
  Shell:RegisterTab({ key = "keep", label = "Keep on me", order = 15, build = keepTab,
    visible = function() return HSQ.Keep ~= nil end })
end
