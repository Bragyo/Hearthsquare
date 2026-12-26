-- The shopping list window (docs/SHOPPING-PLAN.md): a small pop-out that shows
-- one shopping list at a time. Economy/Shopping.lua keeps the lists and does
-- the counting, the vendor reading and the searching; this file only draws
-- and passes the player's clicks on.
--   ShoppingWindow:Open(key, byItself)  show it (on a list when given)
--   ShoppingWindow:Close()              the x
--   ShoppingWindow:Toggle()             /hsq shop, a shift-click on the minimap button
--   ShoppingWindow:Refresh()            draw the list again
--   ShoppingWindow:Rows()               the lines on screen (tests)
-- It opens by itself at a vendor who sells something on a list and at the
-- auction house when a list has something to buy there (setting
-- "shopping.auto"); a window that opened by itself closes with that window.
-- Never in a fight: it waits and opens when the fight ends (Window:AfterFight).
-- Drag it anywhere; the place is kept per character. A plain table, not a module.
-- At the auction house it is made of the game's own parts (the frame, buttons,
-- boxes, scroll bar and menus the auction window is made of), so the two match
-- whatever art the client has (the user, 2026-12-25). Everywhere else it has the
-- Hearthsquare look. Two frames, one for each look, made when first needed;
-- Window.frame is the one on screen (Window:Refresh picks it).
local _, HSQ = ...
local Window = HSQ.ShoppingWindow or {}
HSQ.ShoppingWindow = Window
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util
local Shopping = HSQ.Shopping

Window.WIDTH, Window.ROW_H, Window.VISIBLE = 330, 36, 8
local HEAD_H, PICK_H, LINE_H, PAD, ICON = 30, 30, 28, 10, 24
local ROW_W = Window.WIDTH - 2 * PAD - 14 -- (the scroll bar's room on the right)
local NEW = "\1new" -- the "+ New list" entry of the list box
local NOTE_FOR = 8  -- seconds a note stays under the list
Window.ASK_AGAIN = 5 -- seconds until a question the game could not show is tried again
local DOT = "  \194\183  "

local game = false -- true while the auction house's frame is made or filled (Window:Refresh)
-- the game's own colors for that frame: its gold, its white light, its grey lines
local GAME = { chromeGold = { 1, 0.82, 0 }, mark = { 1, 0.82, 0 }, highlight = { 1, 1, 1, 0.12 }, trimLine = { 1, 1, 1 } } -- fixed color: the game's own

local function role(name, a)
  local c = game and GAME[name]
  if c then return c[1], c[2], c[3], a or c[4] or 1 end
  if HSQ.Skin then return HSQ.Skin:Role(name, a) end
  return 1, 1, 1, a or 1
end

local function store() return Shopping.Store() end

-- A menu at the mouse: at the auction house the game's own, like the menus there.
-- entries as for W.RowMenu; more = true for a line that opens another menu.
local function showMenu(entries)
  local f, M = Window.frame, _G.MenuUtil
  if not (f and f.game and type(M) == "table" and type(M.CreateContextMenu) == "function") then return W.RowMenu(entries) end
  M.CreateContextMenu(f, function(_, root)
    if #entries > 20 and root.SetScrollMode then root:SetScrollMode(400) end
    for _, e in ipairs(entries) do
      local pick = e.onPick
      -- (the menu that is closing must not take the next one along)
      root:CreateButton(e.label, e.more and function() C_Timer.After(0, pick) end or function() pick() end)
    end
  end)
  return true
end

-- The list box of the auction house's frame: the game's own, used like W.Dropdown.
local function gameDropdown(parent, width, onChange)
  local b = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
  b:SetWidth(width)
  b.options, b.onChange = {}, onChange
  local function chosen(v) return b.value == v end
  local function pick(v) C_Timer.After(0, function() b.onChange(v) end) end
  local function lines(_, root)
    for _, o in ipairs(b.options) do
      if o.rule then
        root:CreateDivider()
        root:CreateButton(o.label, function() pick(o.value) end)
      else
        root:CreateRadio(o.label, chosen, pick, o.value)
      end
    end
  end
  -- made again only when something changed (the list is drawn often, also while the menu is open)
  local function update()
    local now = { tostring(b.value) }
    for _, o in ipairs(b.options) do now[#now + 1] = tostring(o.value) .. "=" .. tostring(o.label) end
    now = table.concat(now, "\n")
    if now == b.made then return end
    b.made = now
    b:SetupMenu(lines)
  end
  function b:SetOptions(options) self.options = options; if self.value ~= nil then update() end end
  function b:SetValue(v) self.value = v; update() end
  return b
end

-- The scrolling area of that frame, with the game's thin scroll bar.
local function gameScroll(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent, "ScrollFrameTemplate")
  local child = CreateFrame("Frame", nil, sf)
  child:SetSize(10, 10)
  sf:SetScrollChild(child)
  sf.child = child
  local bar = sf.ScrollBar
  if type(bar) == "table" then
    if bar.SetHideIfUnscrollable then bar:SetHideIfUnscrollable(true) end
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", sf, "TOPRIGHT", 10, 2)
    bar:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 10, -2)
  end
  sf:EnableMouseWheel(true)
  sf:SetScript("OnMouseWheel", function(self, delta)
    local range, at = self:GetVerticalScrollRange(), self:GetVerticalScroll()
    if type(range) ~= "number" or type(at) ~= "number" or type(delta) ~= "number" then return end
    self:SetVerticalScroll(math.max(0, math.min(range, at - delta * Window.ROW_H)))
  end)
  return sf
end

-- Text for one of the game's small questions: the game reads it as a pattern,
-- so a percent sign in a list's name must not start one.
local function popupText(s) return (tostring(s or ""):gsub("%%", "%%%%")) end

-- The questions about a purchase belong to the vendor they were asked at:
-- they go away with the vendor window, and with this one.
local function dropQuestions()
  if type(_G.StaticPopup_Hide) ~= "function" then return end
  pcall(_G.StaticPopup_Hide, "HSQ_SHOP_BUYALL")
  pcall(_G.StaticPopup_Hide, "HSQ_SHOP_BUY")
end

---------------------------------------------------------------------------
-- Where the window stands (per character): its top left corner, so a list
-- that gets longer grows downwards.
---------------------------------------------------------------------------
local function place(f)
  local at = store().at
  f:ClearAllPoints()
  if type(at) == "table" and type(at.x) == "number" and type(at.y) == "number" then
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at.x, at.y)
  else
    f:SetPoint("TOPLEFT", UIParent, "CENTER", 240, 220)
  end
end

local function keepPlace(f)
  local left, top = f:GetLeft(), f:GetTop()
  if type(left) ~= "number" or type(top) ~= "number" then return end
  local at = { x = math.floor(left + 0.5), y = math.floor(top + 0.5) }
  store().at = at
  f:ClearAllPoints()
  f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", at.x, at.y)
end

---------------------------------------------------------------------------
-- Notes: one short line under the list ("Added.", why something did not work)
---------------------------------------------------------------------------
function Window:Note(text)
  self.note = (type(text) == "string" and text ~= "") and text or nil
  self.noteAt = GetTime()
  if self.note then
    local at = self.noteAt
    C_Timer.After(NOTE_FOR, function()
      if Window.noteAt == at then
        Window.note = nil
        if Window.open then Window:Refresh() end
      end
    end)
  end
  if self.open then self:Refresh() end
end

---------------------------------------------------------------------------
-- One line
---------------------------------------------------------------------------
-- The code that starts a name in the item's quality color, or nil. Made from
-- the color's numbers: the game's own ".hex" already starts with "|c" (so
-- "|c" in front of it showed as "|cBlackmouth Oil"), and not every client has it.
local function qualityCode(quality)
  local c = quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
  if type(c) ~= "table" or type(c.r) ~= "number" or type(c.g) ~= "number" or type(c.b) ~= "number" then return nil end
  local function byte(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
  return string.format("|cff%02x%02x%02x", byte(c.r), byte(c.g), byte(c.b))
end

-- The small second line of a row.
local function subText(row, view)
  local parts = {}
  local S = HSQ.Supplies
  if view.raid and row.level and S and S.LEVEL_LABEL then
    parts[#parts + 1] = L[S.LEVEL_LABEL[row.level] or "Optional"]
  end
  local o = row.offer
  if o then
    if o.special then
      parts[#parts + 1] = L["Special price: buy it in the vendor window"]
    elseif o.soldOut then
      parts[#parts + 1] = L["This vendor has none left"]
    else
      parts[#parts + 1] = string.format(L["This vendor sells it: %s"], Shopping.MoneyText(o.cost))
    end
    return table.concat(parts, DOT)
  end
  if row.missing > 0 then parts[#parts + 1] = Util.Plural(row.missing, L["1 missing"], L["%d missing"]) end
  if row.bank > 0 and row.have < row.need then parts[#parts + 1] = string.format(L["%d in the bank"], row.bank) end
  if (row.mail or 0) > 0 and row.have + row.bank < row.need then
    parts[#parts + 1] = string.format(L["%d bought, in the mail"], row.mail)
  end
  if not row.done then
    if row.vendor then
      parts[#parts + 1] = L["Sold by vendors"]
    elseif (row.online or 0) > 0 then
      parts[#parts + 1] = Util.Plural(row.online, L["1 crafter online"], L["%d crafters online"])
    end
  end
  return table.concat(parts, DOT)
end

local function tooltip(r)
  if not (GameTooltip and r.id) then return end
  GameTooltip:SetOwner(r, "ANCHOR_LEFT")
  if not (GameTooltip.SetItemByID and pcall(GameTooltip.SetItemByID, GameTooltip, r.id)) then
    pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. r.id)
  end
  if Shopping:Place() == "auction" then
    GameTooltip:AddLine(L["Click: search the auction house for it"], role("chromeGold"))
  end
  if Window.key and not Shopping:IsRaid(Window.key) then
    GameTooltip:AddLine(L["Click: select this line to change or remove it"], role("chromeMuted"))
  end
  GameTooltip:AddLine(L["Shift-click: link it, like the item in your bags"], role("chromeMuted"))
  GameTooltip:AddLine(L["Right-click: change this line"], role("chromeMuted"))
  GameTooltip:Show()
end

local function makeRow(parent)
  local r = CreateFrame("Button", nil, parent)
  r:SetHeight(Window.ROW_H)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.lit = r:CreateTexture(nil, "BACKGROUND")
  r.lit:SetAllPoints()
  r.lit:SetColorTexture(role("highlight"))
  if game then
    -- the auction list's own row: striped, and its light under the mouse
    r.band = r:CreateTexture(nil, "BACKGROUND", nil, -1)
    r.band:SetAllPoints()
  end
  r.stripe = r:CreateTexture(nil, "ARTWORK")
  r.stripe:SetWidth(3)
  r.stripe:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -3)
  r.stripe:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 3)
  r.stripe:SetColorTexture(role("mark"))
  local hl = r:CreateTexture(nil, "HIGHLIGHT")
  hl:SetAllPoints()
  if game then
    hl:SetAtlas("auctionhouse-ui-row-highlight")
    hl:SetBlendMode("ADD")
  else
    hl:SetColorTexture(role("highlight", 0.18))
  end
  r.tick = r:CreateTexture(nil, "ARTWORK")
  r.tick:SetSize(16, 16)
  r.tick:SetPoint("LEFT", r, "LEFT", 4, 0)
  if game then r.tick:SetAtlas("auctionhouse-icon-checkmark") else r.tick:SetTexture(W.TickArt()) end
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(ICON, ICON)
  r.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  if game then
    r.rim = r:CreateTexture(nil, "OVERLAY")
    r.rim:SetAtlas("auctionhouse-itemicon-small-border")
    r.rim:SetPoint("TOPLEFT", r.icon, "TOPLEFT", -1, 1)
    r.rim:SetPoint("BOTTOMRIGHT", r.icon, "BOTTOMRIGHT", 1, -1)
  end
  r.buy = W.Button(r, "", 64, nil, "crimson")
  r.buy:SetHeight(20)
  r.buy:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r.buy:SetScript("OnClick", function() Window:Buy(r.id) end)
  r.count = W.Text(r, "", "GameFontNormal")
  r.count:SetJustifyH("RIGHT")
  r.count:SetTextColor(role("chromeGold"))
  r.name = W.Text(r, "", "GameFontHighlight")
  r.name:SetJustifyH("LEFT")
  r.name:SetWordWrap(false)
  r.sub = W.Text(r, "", "GameFontDisableSmall")
  r.sub:SetJustifyH("LEFT")
  r.sub:SetWordWrap(false)
  r.div = r:CreateTexture(nil, "BORDER")
  r.div:SetColorTexture(role("trimLine", 0.35))
  r.div:SetHeight(1)
  r.div:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 4, 0)
  r.div:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 0)
  -- the selected line (Window.selected): a soft light and a gold frame
  r.sel = {}
  local light = r:CreateTexture(nil, "BORDER")
  light:SetAllPoints()
  if game then
    light:SetAtlas("auctionhouse-ui-row-select")
    light:SetBlendMode("ADD")
  else
    light:SetColorTexture(role("highlight", 0.22))
  end
  r.sel[1] = light
  local function edge(from, to, upright)
    local t = r:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(role("chromeGold", 0.85))
    t:SetPoint(from, r, from, 0, 0)
    t:SetPoint(to, r, to, 0, 0)
    if upright then t:SetWidth(2) else t:SetHeight(2) end
    r.sel[#r.sel + 1] = t
  end
  if not game then
    edge("TOPLEFT", "TOPRIGHT")
    edge("BOTTOMLEFT", "BOTTOMRIGHT")
    edge("TOPLEFT", "BOTTOMLEFT", true)
    edge("TOPRIGHT", "BOTTOMRIGHT", true)
  end
  for _, t in ipairs(r.sel) do t:Hide() end
  r:SetScript("OnEnter", tooltip)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  r:SetScript("OnClick", function(self, button) Window:RowClick(self, button) end)
  return r
end

local function fillRow(r, row, view, last)
  r.id, r.row, r.done = row.id, row, row.done
  local o = row.offer
  -- sold here: lit, with a stripe
  r.sold = o ~= nil
  r.lit:SetShown(r.sold)
  r.stripe:SetShown(r.sold)
  r.tick:SetShown(row.done)
  r.icon:ClearAllPoints()
  r.icon:SetPoint("LEFT", r, "LEFT", row.done and 24 or 8, 0)
  r.icon:SetTexture(row.icon)
  if r.icon.SetDesaturated then r.icon:SetDesaturated(row.done) end
  r.icon:SetAlpha(row.done and 0.5 or 1)
  -- the Buy button: only for a line this vendor sells for money
  r.canBuy = (o ~= nil and not o.special and not o.soldOut) and true or false
  r.buy:SetShown(r.canBuy)
  if r.canBuy then
    r.buyText = string.format(L["Buy %d"], o.qty)
    r.buy:SetText(r.buyText)
    W.WidenToWords(r.buy)
    local why = (o.resting and L["Wait a moment: your last purchase is still arriving."])
      or (not o.afford and L["You cannot pay for that."]) or nil
    r.buyOn = why == nil
    r.buy:SetEnabledWhy(r.buyOn, why)
  end
  -- the selected line: its frame (its buttons are put on it by placeControls)
  r.picked = Window.selected ~= nil and Window.selected == row.id
  for _, t in ipairs(r.sel) do t:SetShown(r.picked) end
  r.countText = string.format("%d/%d", row.have + row.bank + (row.mail or 0), row.need)
  r.count:SetText(r.countText)
  r.count:Show()
  r.count:ClearAllPoints()
  if r.canBuy then
    r.count:SetPoint("RIGHT", r.buy, "LEFT", -6, 0)
  else
    r.count:SetPoint("RIGHT", r, "RIGHT", -6, 0)
  end
  r.count:SetAlpha(row.done and 0.55 or 1)
  -- the name in its quality color; a finished line is grey
  r.nameText = row.name
  local code = not row.done and qualityCode(row.quality) or nil
  r.nameShown = code and (code .. row.name .. "|r") or row.name
  r.name:SetText(r.nameShown)
  r.name:SetAlpha(row.done and 0.55 or 1)
  r.subText = subText(row, view)
  r.sub:SetText(r.subText)
  r.name:ClearAllPoints()
  r.sub:ClearAllPoints()
  if r.subText == "" then
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 8, 0)
  else
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 8, 1)
    r.sub:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 8, -2)
    r.sub:SetPoint("RIGHT", r.count, "LEFT", -6, 0)
  end
  r.name:SetPoint("RIGHT", r.count, "LEFT", -6, 0)
  r.div:SetShown(not last and not game)
  r:Show()
end

---------------------------------------------------------------------------
-- The selected line (the user, 2026-12-14). A click on a line of one of my
-- own lists selects it: it gets a gold frame and, on the line itself, minus
-- and plus (how many I want), the count (a click on it lets me type the
-- number) and an x that takes the line off the list after a question.
-- One set of buttons serves the whole window; it sits on the selected line.
---------------------------------------------------------------------------
local function makeControls(f)
  local c = CreateFrame("Frame", nil, f)
  c:Hide()
  c.minus = W.Button(c, "-", 20, function() Window:Step(-1) end, "stone")
  c.plus = W.Button(c, "+", 20, function() Window:Step(1) end, "stone")
  c.remove = W.Button(c, "x", 20, function() Window:AskRemove() end, W.Hall() and "stone" or "crimson")
  if game then for _, b in ipairs({ c.minus, c.plus, c.remove }) do b:SetWidth(24) end end
  c.minus:SetHeight(20)
  c.plus:SetHeight(20)
  c.remove:SetHeight(20)
  W.AttachHelp(c.remove, L["Take off the list"], L["Removes this line from the list. It asks first."])
  -- the count is a text of the line; this lies over it and takes the click
  c.hit = CreateFrame("Button", nil, c)
  c.hit:SetScript("OnClick", function() Window:TypeCount() end)
  W.AttachHelp(c.hit, L["How many"], L["Click the number to type how many you want."])
  c.box = W.EditBox(c, 44)
  if c.box.SetNumeric then c.box:SetNumeric(true) end
  if c.box.SetMaxLetters then c.box:SetMaxLetters(4) end
  if c.box.SetJustifyH then c.box:SetJustifyH("CENTER") end
  c.box:SetScript("OnEnterPressed", function(self) Window:CountTyped(self:GetText()) end)
  c.box:SetScript("OnEscapePressed", function() Window:StopTyping() end)
  c.box:HookScript("OnEditFocusLost", function() Window:StopTyping() end)
  c.box:Hide()
  return c
end

-- Put the buttons on the selected line r (nil: no line is selected).
local function placeControls(f, r)
  local c = f.ctl
  if not r then
    c.on, c.row = false, nil
    c:Hide()
    return
  end
  local need = r.row.need
  local typing = Window.typing == r.id
  c:SetParent(r)
  c:ClearAllPoints()
  c:SetAllPoints(r)
  if c.SetFrameLevel and r.GetFrameLevel then c:SetFrameLevel(r:GetFrameLevel() + 2) end
  -- from the right: x, plus, the count (or the box to type it), minus
  c.remove:ClearAllPoints()
  if r.canBuy then
    c.remove:SetPoint("RIGHT", r.buy, "LEFT", -4, 0)
  else
    c.remove:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  end
  c.plus:ClearAllPoints()
  c.plus:SetPoint("RIGHT", c.remove, "LEFT", -4, 0)
  c.box:ClearAllPoints()
  c.box:SetPoint("RIGHT", c.plus, "LEFT", -4, 0)
  c.box:SetShown(typing)
  r.count:ClearAllPoints()
  r.count:SetPoint("RIGHT", c.plus, "LEFT", -5, 0)
  r.count:SetShown(not typing)
  c.hit:ClearAllPoints()
  c.hit:SetPoint("TOPLEFT", r.count, "TOPLEFT", -3, 6)
  c.hit:SetPoint("BOTTOMRIGHT", r.count, "BOTTOMRIGHT", 3, -6)
  c.hit:SetShown(not typing)
  c.minus:ClearAllPoints()
  if typing then
    c.minus:SetPoint("RIGHT", c.box, "LEFT", -4, 0)
  else
    c.minus:SetPoint("RIGHT", r.count, "LEFT", -5, 0)
  end
  -- the name and the small line end at the minus
  r.name:SetPoint("RIGHT", c.minus, "LEFT", -6, 0)
  if r.subText ~= "" then r.sub:SetPoint("RIGHT", c.minus, "LEFT", -6, 0) end
  c.minusOn, c.plusOn = need > 1, need < Shopping.MAX_COUNT
  c.minus:SetEnabledWhy(c.minusOn, L["One is the least. The x takes the line off the list."])
  c.plus:SetEnabledWhy(c.plusOn, string.format(L["Type how many: a number from 1 to %d."], Shopping.MAX_COUNT))
  c.on, c.row = true, r
  c:Show()
end

---------------------------------------------------------------------------
-- Menus and small questions
---------------------------------------------------------------------------
local function ownLists(except)
  local out = {}
  for _, l in ipairs(Shopping:Lists()) do
    if not l.raid and l.key ~= except then out[#out + 1] = l end
  end
  return out
end

-- Ask for a name and make a list of it; after(key) runs with the new list.
-- The window goes to the new list, unless stay is set (a line is moved there).
local function askNew(after, stay)
  W.AskText("HSQ_SHOP_NEW", L["Name your new shopping list"], "", function(text)
    local key, why = Shopping:Create(text)
    if not key then Window:Note(why) return end
    if not stay then
      Shopping:Select(key)
      Window.key = key
      Window:Refresh()
    end
    if after then after(key) end
  end, Shopping.MAX_TITLE, L["Create"])
end

-- A menu of my own lists (but one); pick(key) runs with the choice.
local function listMenu(except, pick)
  local entries = {}
  for _, l in ipairs(ownLists(except)) do
    local key, words = l.key, l.title
    entries[#entries + 1] = { label = words, onPick = function() pick(key) end }
  end
  if Shopping:Count() < Shopping.MAX_LISTS then
    local words = L["+ New list"]
    entries[#entries + 1] = { label = words, onPick = function() askNew(pick, true) end }
  end
  showMenu(entries)
end

-- A menu of the guildmates who are online; pick(name) runs with the choice.
local function memberMenu(pick)
  local Members = HSQ.Members
  local entries = {}
  for _, m in ipairs(Members and Members:List("name") or {}) do
    if m.online and m.name ~= Members.me and #entries < 80 then
      local name = m.name
      entries[#entries + 1] = { label = name, onPick = function() pick(name) end }
    end
  end
  if #entries == 0 then Window:Note(L["No guildmate is online."]) return end
  showMenu(entries)
end

local function materialsNote(n, key)
  local title = Shopping:Title(key) or ""
  if n == 1 then return string.format(L["1 material is on \"%s\" now."], title) end
  return string.format(L["%d materials are on \"%s\" now."], n, title)
end

local function addMaterials(row, key)
  local n, why = Shopping:AddMaterialsOf(key, row.id, math.max(1, row.missing))
  if not n then Window:Note(why) return end
  Window:Note(materialsNote(n, key))
end

-- The "+ Shopping list" buttons on other pages (Artisans): what enough
-- crafts for `count` of what a recipe makes (or of an item) take goes on my
-- shopping list; the window opens on that list and says so.
-- Each returns true, or nil and why.
function Window:AddRecipe(recipeId, count)
  local key, n = Shopping:AddRecipe(recipeId, count)
  if not key then return nil, n end
  self:Open(key)
  self:Note(materialsNote(n, key))
  return true
end

function Window:AddMaterialsOf(itemId, count)
  local key = Shopping:Target()
  if not key then return nil, L["Pick one of your own lists first."] end
  local n, why = Shopping:AddMaterialsOf(key, itemId, count)
  if not n then return nil, why end
  self:Open(key)
  self:Note(materialsNote(n, key))
  return true
end

-- The right-click menu of a line.
function Window:RowMenu(r)
  local row, key = r.row, self.key
  if not (row and key) then return end
  local id = row.id
  local entries = {}
  local function add(words, fn, more) entries[#entries + 1] = { label = words, onPick = fn, more = more } end
  if not Shopping:IsRaid(key) then
    add(L["Change how many"], function()
      W.AskCount(string.format(L["How many %s do you want?"], row.name), row.need, function(n)
        local ok, why = Shopping:SetCount(key, id, n)
        if not ok then Window:Note(why) end
      end, Shopping.MAX_COUNT)
    end)
    add(L["Take off the list"], function() Window:AskRemove(id) end)
    add(L["Move to another list"], function()
      listMenu(key, function(to)
        local ok, why = Shopping:Move(key, id, to)
        if not ok then Window:Note(why) end
      end)
    end, true)
  end
  if row.craftable then
    add(L["Add its materials to a list"], function()
      if Shopping:IsRaid(key) then
        listMenu(nil, function(to) addMaterials(row, to) end)
      else
        addMaterials(row, key)
      end
    end, true)
  end
  if Shopping:IsRaid(key) then
    add(L["Change it in Be Prepared"], function() Window:ToBePrepared() end)
  end
  showMenu(entries)
end

function Window:ToBePrepared()
  local B = HSQ.BePrepared
  if B and B.Open then B:Open("shopping") end
end

-- The "..." button: what can be done with the list on screen.
function Window:Menu()
  local key = self.key
  local entries = {}
  local function add(words, fn, more) entries[#entries + 1] = { label = words, onPick = fn, more = more } end
  if Shopping:Count() < Shopping.MAX_LISTS then
    add(L["+ New list"], function() askNew() end)
  end
  if key and Shopping:IsOwn(key) then
    add(L["Rename this list"], function()
      W.AskText("HSQ_SHOP_RENAME", L["A new name for this list"], Shopping:Title(key) or "", function(text)
        local ok, why = Shopping:Rename(key, text)
        if not ok then Window:Note(why) end
      end, Shopping.MAX_TITLE)
    end)
    add(L["Delete this list"], function()
      local ask = string.format(L["Delete the shopping list \"%s\"? Its lines are gone for good."], Shopping:Title(key) or "")
      W.Confirm("HSQ_SHOP_DELETE", popupText(ask), function() Shopping:Delete(key) end)
    end)
  end
  if key then
    add(L["Send to a guildmate"], function()
      memberMenu(function(name)
        local ok, why = Shopping:Send(key, name)
        Window:Note(ok and string.format(L["Sent to %s. They are asked whether to add it."], name) or why)
      end)
    end, true)
    add(L["Write into chat"], function() Window:ChatMenu(key) end, true)
  end
  local on = HSQ.Settings:Get("shopping.auto") and true or false
  add(on and L["Opens by itself: on"] or L["Opens by itself: off"], function()
    HSQ.Settings:Set("shopping.auto", not on)
    Window:Note(on and L["The window no longer opens by itself."]
      or L["The window opens by itself at a vendor and at the auction house."])
  end)
  showMenu(entries)
end

-- Where to write the list: guild, group, or a whisper to a guildmate.
function Window:ChatMenu(key)
  local entries = {}
  local function post(channel, target)
    local n, why = Shopping:Post(key, channel, target)
    if not n then Window:Note(why) end
  end
  local function add(words, fn, more) entries[#entries + 1] = { label = words, onPick = fn, more = more } end
  if type(_G.IsInGuild) == "function" and _G.IsInGuild() then
    add(L["Guild chat"], function() post("GUILD") end)
  end
  if type(_G.IsInRaid) == "function" and _G.IsInRaid() then
    add(L["Raid chat"], function() post("RAID") end)
  elseif type(_G.IsInGroup) == "function" and _G.IsInGroup() then
    add(L["Group chat"], function() post("PARTY") end)
  end
  add(L["Whisper a guildmate"], function()
    memberMenu(function(name) post("WHISPER", name) end)
  end, true)
  showMenu(entries)
end

---------------------------------------------------------------------------
-- What the buttons do
---------------------------------------------------------------------------
-- A click on a line. Right: its menu. Shift: like a shift-click on the item.
-- At the auction house: search for it.
function Window:RowClick(r, button)
  if not r.id then return end
  if button == "RightButton" then return self:RowMenu(r) end
  if type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown() then
    if not Shopping:ShiftClick(r.id) then self:Note(L["The game is still loading this item. Try again in a moment."]) end
    return
  end
  -- A plain click selects the line; a click on the selected line lets go of
  -- it. At the auction house the click also searches (as before), and there a
  -- second click searches again and the line stays selected.
  local id = r.id
  local auction = Shopping:Place() == "auction"
  if self.selected == id and not auction then self:SelectLine(nil) else self:SelectLine(id) end
  if auction then
    local ok, why = Shopping:Search(id)
    if not ok then self:Note(why) end
  end
end

-- Select a line of one of my own lists (nil: none). "For the raid" follows
-- Be Prepared and has nothing to change here, so no line is selected on it.
function Window:SelectLine(id)
  if id and not (self.key and not Shopping:IsRaid(self.key)) then id = nil end
  if self.selected == id then return end
  self.selected, self.selectedOn, self.typing = id, id and self.key or nil, nil
  self:Refresh()
end

-- The row of the selected line while its buttons are on it, or nil.
function Window:SelectedRow()
  local c = self.frame and self.frame.ctl
  if c and c.on and c.row and c.row.row and c.row.id == self.selected then return c.row end
  return nil
end

-- Minus and plus on the selected line: one fewer, one more. One is the least;
-- only the x takes a line off the list.
function Window:Step(by)
  local r = self:SelectedRow()
  if not (r and self.key) then return end
  local n = math.max(1, math.min(Shopping.MAX_COUNT, r.row.need + by))
  if n == r.row.need then return end
  self.typing = nil
  local ok, why = Shopping:SetCount(self.key, r.id, n)
  if not ok then self:Note(why) end
end

-- A click on the count of the selected line: a small box to type the number into.
function Window:TypeCount()
  local r = self:SelectedRow()
  if not r then return end
  self.typing = r.id
  self:Refresh()
  r = self:SelectedRow()
  if not r then self.typing = nil return end
  local box = self.frame.ctl.box
  box:SetText(tostring(r.row.need))
  box:SetFocus()
  if box.HighlightText then box:HighlightText() end
end

-- Enter in that box: the number typed is how many I want.
function Window:CountTyped(text)
  local id, key = self.typing, self.key
  if not (id and key) then return end
  self.typing = nil
  local n = tonumber(text)
  local ok, why = Shopping:SetCount(key, id, n and math.floor(n) or 0)
  if not ok then self:Note(why) end
  self:Refresh()
end

-- Escape, or a click somewhere else: the number stays as it was.
function Window:StopTyping()
  if not self.typing then return end
  self.typing = nil
  self:Refresh()
end

-- The x of the selected line, and "Take off the list" in the right-click menu.
-- It asks first (the user, 2026-12-14: somebody may click it by accident).
function Window:AskRemove(id)
  local key = self.key
  id = id or self.selected
  if not (key and id) or Shopping:IsRaid(key) then return end
  local ask = string.format(L["Take %s off the list \"%s\"?"], Shopping.Name(id), Shopping:Title(key) or "")
  W.Confirm("HSQ_SHOP_REMOVE", popupText(ask), function() Shopping:Remove(key, id) end)
end

-- The Buy button of a line (the player's own click). A line that costs as
-- much as the game's own vendor window asks about asks first; the yes buys
-- exactly what the question showed, or nothing.
--   shown, key: only from that question's yes (the offer it showed, the list).
function Window:Buy(id, shown, key)
  key = key or self.key
  if not (key and id) then return end
  local ok, why, name = Shopping:Buy(key, id, shown)
  if ok == "ask" then
    local offer = why
    local ask = string.format(L["Buy %d x %s from this vendor for %s?"], offer.qty, name or Shopping.Name(id),
      Shopping.MoneyText(offer.cost))
    W.Confirm("HSQ_SHOP_BUY", popupText(ask), function() Window:Buy(id, offer, key) end)
    return
  end
  if not ok then self:Note(why) return end
  -- the button rests a moment; look again when the rest is over
  C_Timer.After(Shopping.HOLD + 0.1, function() if Window.open then Window:Refresh() end end)
end

-- The red button under the list: "Buy all" at a vendor, "Shop with Auctionator" at the auction house.
function Window:ShopButton()
  local key, where = self.key, Shopping:Place()
  if not key then return end
  if where == "vendor" then
    local plan = Shopping:BuyPlan(key)
    if #plan.lines == 0 then return end
    if not plan.afford then self:Note(L["You cannot pay for all of it."]) return end
    local cost = Shopping.MoneyText(plan.total)
    local ask = #plan.lines == 1 and string.format(L["Buy 1 item from this vendor for %s?"], cost)
      or string.format(L["Buy %d items from this vendor for %s?"], #plan.lines, cost)
    -- (the yes buys this plan and no other: with another vendor, other lines
    -- or other prices by then, nothing is bought and a note says so)
    W.Confirm("HSQ_SHOP_BUYALL", popupText(ask), function()
      local n, whyNot = Shopping:BuyAll(plan)
      if not n then Window:Note(whyNot) return end
      C_Timer.After(Shopping.HOLD + 0.1, function() if Window.open then Window:Refresh() end end)
    end)
  elseif where == "auction" then
    local n, why = Shopping:ShopAll(key)
    if not n then self:Note(why) end
  end
end

-- The add box changed. A shift-clicked item arrives as the game's colored
-- link, and the link of a common item is white: on the light box it could not
-- be read. So the box shows the item's plain name in its own ink, whatever the
-- item's quality, and the window remembers which item the name stands for.
function Window:BoxChanged(box)
  local f = self.frame
  local text = box:GetText() or ""
  local id = tonumber(text:match("|Hitem:(%d+)"))
  if id then
    local name = text:match("|h%[(.-)%]|h")
    if not name or name == "" then name = Shopping.Name(id) end
    self.boxItem = { id = id, text = name }
    box:SetText(name) -- (the game comes back here once more, with the plain name)
    if box.SetCursorPosition then box:SetCursorPosition(#name) end
    text = name
  elseif self.boxItem and text ~= self.boxItem.text then
    self.boxItem = nil -- typed over: the words in the box count again
  end
  if f and f.boxHint then f.boxHint:SetShown(text == "") end
end

-- The Add button: the item in the box, and how many of it I want in the end
-- (the small box). An item that is on the list already gets that count; it is
-- not added on top.
function Window:AddTyped()
  local f, key = self.frame, self.key
  if not (f and key) then return end
  local text = f.box:GetText()
  local picked = self.boxItem
  local id, why
  if picked and picked.text == text then
    id = picked.id -- a shift-clicked item: the item itself, not a search for its name
  else
    id, why = Shopping.FindItem(text)
  end
  if not id then self:Note(why) return end
  local count = math.floor(tonumber(f.qty:GetText()) or 0)
  if count < 1 then count = 1 end
  count = math.min(count, Shopping.MAX_COUNT)
  local ok, was = Shopping:Want(key, id, count)
  if not ok then self:Note(was) return end
  self.boxItem = nil
  f.box:SetText("")
  f.box:ClearFocus()
  self:Note(was and string.format(L["%s was on the list already. Its count is %d now."], Shopping.Name(id), count) or nil)
end

-- The Catalog button: the pop-up Be Prepared picks consumables from.
function Window:Catalog()
  local key, Picker = self.key, HSQ.SupplyPicker
  if not (key and Picker and Picker.Open) then return end
  local Catalog = HSQ.SupplyCatalog
  Picker:Open({
    title = string.format(L["Add to %s"], Shopping:Title(key) or ""),
    list = function()
      local on = {}
      local view = Shopping:View(key)
      for _, r in ipairs(view and view.rows or {}) do on[r.id] = true end
      return on
    end,
    add = function(id, count)
      local n = tonumber(count) or (Catalog and Catalog.DefaultCount and Catalog.DefaultCount(id)) or 1
      return Shopping:Add(key, id, math.max(1, math.min(Shopping.MAX_COUNT, math.floor(n))))
    end,
  })
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
-- The auction house's frame: its window without the portrait, and the sunken
-- field its lists stand in.
local function gameFrame()
  local f = CreateFrame("Frame", "HearthsquareShoppingListAuction", UIParent, "DefaultPanelTemplate")
  f.game = true
  f.pad, f.head, f.wide = 12, 32, 340
  f.rowW = f.wide - 2 * f.pad - 20
  local base = f:GetFrameLevel()
  -- (the game's own panels keep their border at a fixed high level, which would
  -- show through a window in front; here it stands just above this window's parts)
  for i, part in ipairs({ f.NineSlice or false, f.TitleContainer or false }) do
    if type(part) == "table" and type(base) == "number" then part:SetFrameLevel(base + 15 + i) end
  end
  local bar = f.TitleContainer
  f.title = type(bar) == "table" and type(bar.TitleText) == "table" and bar.TitleText or nil
  if not f.title then
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOP", f, "TOP", 0, -6)
  end
  f.title:SetText(L["Shopping list"])
  f.close = CreateFrame("Button", nil, f, "UIPanelCloseButtonDefaultAnchors")
  if type(base) == "number" then f.close:SetFrameLevel(base + 18) end
  f.field = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
  local back = f.field:CreateTexture(nil, "BACKGROUND", nil, -4)
  back:SetAtlas("auctionhouse-background-sell-right")
  back:SetPoint("TOPLEFT", 3, -3)
  back:SetPoint("BOTTOMRIGHT", -3, 2)
  return f
end

local function build()
  local f = game and gameFrame() or CreateFrame("Frame", "HearthsquareShoppingList", UIParent, "BackdropTemplate")
  if not game then f.pad, f.head, f.wide, f.rowW = PAD, HEAD_H, Window.WIDTH, ROW_W end
  local pad, head = f.pad, f.head
  f:SetSize(f.wide, 200)
  HSQ.Widgets.Stack(f)
  f:SetClampedToScreen(true)
  if game then
    if HSQ.Skin then HSQ.Skin:MarkDark(f) end
  elseif HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(f, { corner = 12 })
  elseif f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  if HSQ.Skin then HSQ.Skin:MarkDark(f) end
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    keepPlace(self)
  end)

  if not game then
    f.title = W.Text(f, L["Shopping list"], "GameFontNormal")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + 2, -10)
    f.title:SetTextColor(role("chromeGold"))
    f.close = HSQ.Skin:CloseButton(f)
    f.close:SetSize(26, 26)
    f.close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
  end
  f.close:SetScript("OnClick", function() Window:Close() end)
  f.menu = W.Button(f, "...", 28, function() Window:Menu() end, "quiet")
  f.menu:SetHeight(20)
  if not game then f.menu:SetPoint("RIGHT", f.close, "LEFT", -2, 0) end
  W.AttachHelp(f.menu, L["List menu"], L["Rename or delete this list, send it to a guildmate, write it into chat, or stop the window from opening by itself."])

  f.pick = game and gameDropdown(f, 176, function(v) Window:Pick(v) end)
    or W.Dropdown(f, 196, {}, function(v) Window:Pick(v) end)
  f.pick:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -head)
  f.tally = W.Text(f, "", "GameFontDisableSmall")
  f.tally:SetPoint("LEFT", f.pick, "RIGHT", 8, 0)
  f.tally:SetPoint("RIGHT", f, "RIGHT", -pad, 0)
  if game then
    -- (the title bar holds the x alone, as on the auction window: the menu stands by the list box)
    f.menu:SetPoint("LEFT", f.pick, "RIGHT", 6, 0)
    f.menu:SetHeight(22)
    f.tally:ClearAllPoints()
    f.tally:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -head - 7)
    f.tally:SetWidth(f.wide - 176 - 28 - 2 * pad - 12)
  elseif W.Hall() then
    f.tally:ClearAllPoints()
    f.tally:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD - 2, -HEAD_H - 6)
    f.tally:SetWidth(Window.WIDTH - 196 - 3 * PAD)
  end
  f.tally:SetJustifyH("RIGHT")
  f.tally:SetWordWrap(false)

  f.scroll = game and gameScroll(f) or W.Scroll(f)
  if game then
    f.field:SetPoint("TOPLEFT", f.scroll, "TOPLEFT", -4, 4)
    f.field:SetPoint("BOTTOMRIGHT", f.scroll, "BOTTOMRIGHT", 4, -4)
  end
  f.rows = {}
  f.ctl = makeControls(f)
  f.empty = W.Text(f, "", "GameFontDisable")
  f.empty:SetJustifyH("CENTER")
  f.empty:SetWidth(f.wide - 4 * pad)

  -- under the list, at a vendor or the auction house: a hint and the red button
  f.shop = W.Button(f, "", 150, function() Window:ShopButton() end, "crimson")
  f.shopHint = W.Text(f, "", "GameFontDisableSmall")
  f.shopHint:SetJustifyH("LEFT")
  f.shopHint:SetJustifyV("MIDDLE")
  f.shopHint:SetWordWrap(true)
  f.shopHint:SetMaxLines(2)

  -- an own list: the box that takes an item, how many, Add; then Catalog and Clear done
  f.box = W.LinkBox(f, 190)
  f.box:SetScript("OnEnterPressed", function() Window:AddTyped() end)
  W.AttachHelp(f.box, L["Add an item"], L["Click here, then shift-click an item in your bags, in chat, at a vendor or in the Loot Atlas. Or type its name or its number. Then press Add."])
  f.boxHint = W.Text(f.box, L["Shift-click an item or type a name"], "GameFontDisableSmall")
  f.boxHint:SetPoint("LEFT", f.box, "LEFT", game and 2 or 8, 0)
  if game then -- (never out of the box, in any language)
    f.boxHint:SetPoint("RIGHT", f.box, "RIGHT", -4, 0)
    f.boxHint:SetWordWrap(false)
  end
  f.box:HookScript("OnTextChanged", function(self) Window:BoxChanged(self) end)
  f.qty = W.EditBox(f, 44)
  if f.qty.SetNumeric then f.qty:SetNumeric(true) end
  if f.qty.SetMaxLetters then f.qty:SetMaxLetters(4) end
  f.qty:SetText("1")
  W.AttachHelp(f.qty, L["How many"], L["How many of the item you want to have in the end."])
  f.add = W.Button(f, L["Add"], 56, function() Window:AddTyped() end, "crimson")
  W.WidenToWords(f.add, 16) -- ("Добавить")
  f.catalog = W.Button(f, L["Catalog"], 80, function() Window:Catalog() end, "stone")
  W.WidenToWords(f.catalog)
  W.AttachHelp(f.catalog, L["Catalog"], L["Opens a list of consumables to pick from: flasks, food, reagents, what guild crafters make and what is in your bags. Every click adds one."])
  f.clear = W.Button(f, L["Clear done"], 96, function()
    if Window.key then Shopping:ClearDone(Window.key) end
  end, "quiet")
  W.WidenToWords(f.clear)
  W.AttachHelp(f.clear, L["Clear done"], L["Takes the ticked lines off this list."])

  -- the raid list: where it comes from, and the way there
  f.raidHint = W.Text(f, L["From Be Prepared. It changes by itself."], "GameFontDisableSmall")
  f.raidHint:SetJustifyH("LEFT")
  f.raidHint:SetWordWrap(false)
  f.prep = W.Button(f, L["Be Prepared"], 100, function() Window:ToBePrepared() end, "stone")
  W.WidenToWords(f.prep)
  W.AttachHelp(f.prep, L["Be Prepared"], L["Opens Be Prepared, where this list is made: what your guild and you want for the raid."])

  f.note = W.Text(f, "", "GameFontHighlightSmall")
  f.note:SetJustifyH("LEFT")
  f.note:SetWidth(f.wide - 2 * pad - 4)

  place(f)
  f:Hide()
  return f
end

-- Lay the parts out from the top; the window is as tall as what it holds.
local function arrange(f, view, shown)
  local own = not view.raid
  local pad = f.pad
  local where = Shopping:Place()
  local y = f.head + PICK_H + (f.game and 4 or 0)
  local rowsH = math.max(1, math.min(shown, Window.VISIBLE)) * Window.ROW_H
  f.scroll:ClearAllPoints()
  f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
  f.scroll:SetSize(f.rowW, rowsH)
  f.empty:ClearAllPoints()
  f.empty:SetPoint("CENTER", f.scroll, "CENTER", 0, 0)
  y = y + rowsH + (f.game and 12 or 6)

  local shop = f.shopText ~= nil
  f.shop:SetShown(shop)
  f.shopHint:SetShown(where ~= nil and f.hintText ~= nil)
  if where ~= nil and (shop or f.hintText) then
    f.shop:ClearAllPoints()
    f.shop:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
    -- beside the button there is room for half the words only (it ended in
    -- "..."; the user's screenshot of 2026-12-14): there it takes two lines,
    -- as high as the button
    f.shopHint:ClearAllPoints()
    if shop then
      f.shopHint:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 2, -y + 2)
      f.shopHint:SetPoint("BOTTOMRIGHT", f.shop, "BOTTOMLEFT", -6, -2)
    else
      f.shopHint:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 2, -y - 6)
      f.shopHint:SetPoint("RIGHT", f, "RIGHT", -pad, 0)
    end
    y = y + LINE_H
  end

  for _, part in ipairs({ f.box, f.qty, f.add, f.catalog, f.clear }) do part:SetShown(own) end
  f.raidHint:SetShown(not own)
  f.prep:SetShown(not own)
  if own then
    f.add:ClearAllPoints()
    f.add:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
    f.qty:ClearAllPoints()
    f.qty:SetPoint("RIGHT", f.add, "LEFT", -6, 0)
    f.box:ClearAllPoints()
    f.box:SetPoint("TOPLEFT", f, "TOPLEFT", pad + (f.game and 6 or 0), -y - (f.game and 1 or 0)) -- (the game's box has its edge outside)
    f.box:SetPoint("RIGHT", f.qty, "LEFT", f.game and -12 or -6, 0)
    y = y + LINE_H
    f.catalog:ClearAllPoints()
    f.catalog:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -y)
    f.clear:ClearAllPoints()
    f.clear:SetPoint("LEFT", f.catalog, "RIGHT", 6, 0)
    y = y + LINE_H
  else
    f.prep:ClearAllPoints()
    f.prep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -pad, -y)
    f.raidHint:ClearAllPoints()
    f.raidHint:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 2, -y - 6)
    f.raidHint:SetPoint("RIGHT", f.prep, "LEFT", -6, 0)
    y = y + LINE_H
  end

  f.note:SetShown(Window.note ~= nil)
  if Window.note then
    f.note:ClearAllPoints()
    f.note:SetPoint("TOPLEFT", f, "TOPLEFT", pad + 2, -y)
    local h = f.note.GetStringHeight and f.note:GetStringHeight()
    y = y + math.max(14, math.min(type(h) == "number" and h or 14, 42)) + 4
  end
  f:SetHeight(y + (f.game and 8 or 6))
end

-- The words under the list at a vendor or the auction house.
local function shopWords(f, view)
  local where = Shopping:Place()
  f.shopText, f.hintText, f.shopOn = nil, nil, false
  if where == "vendor" then
    local plan = Shopping:BuyPlan(view.key)
    local n = 0
    for _, r in ipairs(view.rows) do if r.offer then n = n + 1 end end
    if n == 0 then
      f.hintText = L["This vendor sells nothing on this list."]
    else
      f.hintText = Util.Plural(n, L["This vendor has 1 of your lines"], L["This vendor has %d of your lines"])
    end
    if #plan.lines > 0 then
      f.shopText = string.format(L["Buy all: %s"], Shopping.MoneyText(plan.total))
      f.shopOn = plan.afford
      f.shop:SetEnabledWhy(plan.afford, L["You cannot pay for all of it."])
    end
  elseif where == "auction" then
    f.hintText = L["Click a line to search for it"]
    if Shopping:HasAuctionator() then
      local lines = Shopping:ShopLines(view.key)
      f.shopText = L["Shop with Auctionator"]
      f.shopOn = #lines > 0
      f.shop:SetEnabledWhy(f.shopOn, L["Nothing on this list is bought at the auction house."])
    end
  end
  f.shop:SetText(f.shopText or "")
  if f.shopText then W.WidenToWords(f.shop) end
  f.shopHint:SetText(f.hintText or "")
end

local function fill(f, view)
  -- the list box: every list, then "+ New list"
  local options = {}
  for _, l in ipairs(Shopping:Lists()) do
    local value, words = l.key, l.title
    options[#options + 1] = { value = value, label = words }
  end
  if Shopping:Count() < Shopping.MAX_LISTS then
    local words = L["+ New list"]
    options[#options + 1] = { value = NEW, label = words, rule = true }
  end
  f.pick:SetOptions(options)
  f.pick:SetValue(view.key)
  if view.raid then
    f.tallyText = view.total == 0 and "" or Util.Plural(view.open, L["1 to get"], L["%d to get"])
  else
    f.tallyText = view.total == 0 and "" or string.format(L["%d of %d done"], view.done, view.total)
  end
  f.tally:SetText(f.tallyText)

  -- the selected line: only on the list it was selected on, and while it is there
  if Window.selected then
    local there = false
    if not view.raid and Window.selectedOn == view.key then
      for _, row in ipairs(view.rows) do
        if row.id == Window.selected then there = true end
      end
    end
    if not there then Window.selected, Window.selectedOn, Window.typing = nil, nil, nil end
  end

  local child = f.scroll.child
  child:SetWidth(f.rowW)
  child:SetHeight(math.max(1, #view.rows) * Window.ROW_H)
  local picked
  for i, row in ipairs(view.rows) do
    local r = f.rows[i]
    if not r then
      r = makeRow(child)
      f.rows[i] = r
    end
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", child, "TOPLEFT", 0, -(i - 1) * Window.ROW_H)
    r:SetPoint("TOPRIGHT", child, "TOPRIGHT", 0, -(i - 1) * Window.ROW_H)
    fillRow(r, row, view, i == #view.rows)
    if r.band then r.band:SetAtlas(i % 2 == 1 and "auctionhouse-rowstripe-1" or "auctionhouse-rowstripe-2") end
    if r.picked then picked = r end
  end
  for i = #view.rows + 1, #f.rows do
    f.rows[i]:Hide()
    f.rows[i].id, f.rows[i].row, f.rows[i].picked = nil, nil, false
  end
  placeControls(f, picked)
  f.count = #view.rows
  if #view.rows == 0 then
    f.emptyText = view.raid and L["Nothing to get: you have everything for the raid."]
      or L["This list is empty. Add what you want to buy below."]
  else
    f.emptyText = nil
  end
  f.empty:SetText(f.emptyText or "")
  f.empty:SetShown(f.emptyText ~= nil)

  shopWords(f, view)
  f.noteText = Window.note
  f.note:SetText(Window.note or "")
  arrange(f, view, #view.rows)
  if f.scroll.UpdateBar then f.scroll:UpdateBar() end
end

-- Run fn with the widget kit making the game's own buttons and boxes, not ours.
local function inGameLook(fn, ...)
  local Skin = HSQ.Skin
  local was = Skin and Skin.forced
  game = true
  if Skin then Skin.forced = false end
  local ok, err = pcall(fn, ...)
  game = false
  if Skin then Skin.forced = was end
  if not ok then error(err, 0) end
end

-- The frame of this look comes up with the list; the other one goes away.
local function show(self, look, view)
  self.frames = self.frames or {}
  local f = self.frames[look]
  if not f then
    f = build()
    self.frames[look] = f
  end
  local old = self.frame
  if old and old ~= f then
    old:Hide()
    place(f) -- (where the other one stood)
  end
  self.frame = f
  fill(f, view)
  f:Show()
end

-- Draw the list on screen again. True when the window shows afterwards.
function Window:Refresh()
  if not self.open then return false end
  local key = self.key
  local view = key and Shopping:View(key)
  if not view then
    key = Shopping:Current()
    view = key and Shopping:View(key)
  end
  if not view then
    -- no list at all (every own list deleted, Be Prepared off): an empty one of my own
    key = Shopping:Target()
    view = key and Shopping:View(key)
  end
  if not view then return false end
  self.key = key
  local look = Shopping:Place() == "auction" and "game" or "own"
  if look == "game" then inGameLook(show, self, look, view) else show(self, look, view) end
  return true
end

-- The list box: another list, or "+ New list".
function Window:Pick(value)
  if value == NEW then
    if self.frame then self.frame.pick:SetValue(self.key) end
    askNew()
    return
  end
  if Shopping:Select(value) then
    self.key = value
    self:Refresh()
  end
end

-- Show the window. key: the list to show (the one shown last when not given).
-- byItself: it opened at a vendor or the auction house and closes with it.
function Window:Open(key, byItself)
  if key and Shopping:Select(key) then self.key = key else self.key = Shopping:Current() end
  local was = self.open
  self.open = true
  if byItself then
    if not was then self.byItself = true end
  else
    self.byItself = false
    store().shown = true
  end
  return self:Refresh()
end

-- The x. byItself: the vendor or auction window closed and took it along.
function Window:Close(byItself)
  self.open = false
  self.byItself = false
  if not byItself then
    store().shown = nil
    -- closed by hand at a vendor or the auction house: it stays closed there
    self.dismissed = Shopping:Place() ~= nil
  end
  dropQuestions()
  self.selected, self.selectedOn, self.typing = nil, nil, nil
  if type(_G.StaticPopup_Hide) == "function" then pcall(_G.StaticPopup_Hide, "HSQ_SHOP_REMOVE") end
  if self.frame then self.frame:Hide() end
  if GameTooltip then GameTooltip:Hide() end
end

function Window:Toggle()
  if self.open then self:Close() else self:Open() end
end

-- The lines on screen, for tests and for code that wants to point at them.
function Window:Rows()
  local out = {}
  local f = self.frame
  if not (f and self.open) then return out end
  for i = 1, f.count or 0 do out[#out + 1] = f.rows[i] end
  return out
end

---------------------------------------------------------------------------
-- Opening by itself, and the question about a list a guildmate sent
---------------------------------------------------------------------------
-- Nothing of the shopping list opens by itself in a fight (the user,
-- 2026-12-11: pop-ups only outside of combat). What would have opened waits,
-- and Window:AfterFight opens it. It makes no sound of its own when it opens.
-- In a fight right now? UI/Notify.lua keeps the answer for every pop-up.
local function inFight()
  local N = HSQ.Notify
  if N and N.InCombat then return N.InCombat() end
  return type(_G.InCombatLockdown) == "function" and _G.InCombatLockdown() and true or false
end

-- over: the fight ended this very moment (the game says so; no need to ask).
local function tryAuto(over)
  if Window.open or Window.dismissed or not Shopping:Place() then return end
  if not HSQ.Settings:Get("shopping.auto") then return end
  if not over and inFight() then return end -- (still at the vendor after the fight: AfterFight opens it)
  local key = Shopping:Wants()
  if key then Window:Open(key, true) end
end

-- A list that still waits for its answer is asked about again a little later
-- (the game had no free question box, or took the question away).
local function askLater()
  if Window.askTimer then return end
  Window.askTimer = true
  C_Timer.After(Window.ASK_AGAIN, function()
    Window.askTimer = nil
    Window:AskOffer()
  end)
end

-- "Neo Andersons sent you a shopping list": asked once, never in a fight.
-- over: the fight ended this very moment.
function Window:AskOffer(over)
  local o = Shopping:Offered()
  if not o or self.asking then return end
  if not over and inFight() then return end -- (AfterFight asks)
  self.asking = true
  local ask = #o.items == 1
    and string.format(L["%s sent you a shopping list: \"%s\" (1 item). Add it to your lists?"], o.from, o.title)
    or string.format(L["%s sent you a shopping list: \"%s\" (%d items). Add it to your lists?"], o.from, o.title, #o.items)
  local shown = popupText(ask)
  StaticPopupDialogs["HSQ_SHOP_OFFER"] = {
    text = shown,
    button1 = L["Add it"], button2 = L["No"],
    OnAccept = function()
      Window.asking = false
      local key, why = Shopping:Accept()
      if key then Window:Open(key) elseif why then HSQ:Print(why) end
    end,
    -- Only the player's own no (the button, or Escape) turns the list down.
    -- The game calls this too when it could not show the question at all (no
    -- free question box: it hands over no dialog) and when another box pushed
    -- this one away: that is nobody's answer, and the list keeps waiting.
    OnCancel = function(dialog, _, reason)
      Window.asking = false
      if dialog ~= nil and reason == "clicked" then Shopping:Decline() end
    end,
    -- gone from the screen, however it went: a list that still waits is asked about again
    OnHide = function()
      Window.asking = false
      if Shopping:Offered() then askLater() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  local dialog = StaticPopup_Show("HSQ_SHOP_OFFER")
  if dialog == nil then
    -- the game showed nothing: the list waits, and is asked about again shortly
    self.asking = false
    askLater()
    return
  end
  if type(dialog) == "table" and W.ShowDim then W.ShowDim(dialog) end
end

HSQ:On("SHOPPING_CHANGED", function()
  if Window.open then Window:Refresh() else tryAuto() end
end)
HSQ:On("SHOPPING_PLACE", function(where)
  if where then
    Window.dismissed = false
    if Window.open then Window:Refresh() else tryAuto() end
  else
    Window.dismissed = false
    if Window.open and Window.byItself then Window:Close(true) elseif Window.open then Window:Refresh() end
  end
  -- away from the vendor: a question about a purchase there goes with it
  if where ~= "vendor" then dropQuestions() end
end)
HSQ:On("SHOPPING_OFFER", function() Window:AskOffer() end)
for _, ev in ipairs({ "SUPPLIES_CHANGED", "ATLAS_NAMES", "PROFESSIONS_UPDATED" }) do
  HSQ:On(ev, function() if Window.open then Window:Refresh() end end)
end
HSQ:On("SETTING_CHANGED", function(key)
  if (key == "shopping.auto" or key == "*") and Window.open then Window:Refresh() end
end)
-- The fight is over: what waited comes now. The window that was open before
-- a reload, the window at a vendor or the auction house I am still at, and
-- the question about a list that arrived meanwhile.
function Window:AfterFight()
  if self.restore then
    self.restore = nil
    if not self.open then self:Open() end
  end
  tryAuto(true)
  self:AskOffer(true)
end
HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() Window:AfterFight() end)
-- at login: a window that was left open comes back (after the fight, when I log in or reload in one)
HSQ:On("READY", function()
  -- (read without making the saved table: most characters never open the window)
  local s = HSQ.DB and HSQ.DB.char and HSQ.DB.char.shopping
  if not (type(s) == "table" and s.shown) then return end
  if inFight() then Window.restore = true else Window:Open() end
end)
