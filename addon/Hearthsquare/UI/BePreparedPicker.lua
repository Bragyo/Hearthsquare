-- Be Prepared: the window to pick consumables from (the user, 2026-12-04: "they
-- should click a button and get a list popup of all consumes organized
-- correctly and click on the consume they want to add ... and i can click as
-- many items as i want", and "allow a search bar for items").
-- One window for every list: the page that opens it says what a click adds to.
--   HSQ.SupplyPicker:Open({
--     title = "Add to my list",                    -- the window's heading (already translated)
--     list = function() return { [id] = true } end, -- the items on that list now
--     add = function(id, count) return ok, why end,
--   })
-- The window stays open: every click on a row adds one item. The catalog is
-- Raid/SupplyCatalog.lua (the addon's consumables by kind, what the guild's
-- crafters make, the consumables in your bags).
local _, HSQ = ...
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util
local Catalog = HSQ.SupplyCatalog
local Supplies = HSQ.Supplies

local Picker = {}
HSQ.SupplyPicker = Picker

local DOT = "  \194\183  "
local GREY = { 0.55, 0.55, 0.55 } -- fixed color: grey for an item that is on the list already
local WHITE = { 1, 1, 1 } -- common items: the normal ink (the skin turns white into ink)
local HEAD = { 1, 0.82, 0 } -- fixed color: the game's gold for a section heading
local ALL = "\1all"
local WIDTH, HEIGHT, ROW_H = 420, 520, 40 -- (40: a row has a name and a small line under it; at 32 the line sat on the name)

local function qualityColor(id)
  local Atlas = HSQ.Atlas
  if not (Atlas and Atlas.NameOf) then return nil end
  local _, quality = Atlas.NameOf(id, true)
  local c = quality and _G.ITEM_QUALITY_COLORS and _G.ITEM_QUALITY_COLORS[quality]
  if c then return { c.r, c.g, c.b } end
  return nil
end

-- How many of an item are in my bags, or nil where the game does not say.
local function inBags(id)
  local Keep = HSQ.Keep
  if not (Keep and Keep.Carried) then return nil end
  local ok, have = pcall(Keep.Carried, id)
  return ok and have or nil
end

local function noIcon(tex) tex:SetTexture(nil) end

-- The rows of the list for a built catalog, a search and a section choice:
-- a heading row per section, then its items. on = { [id] = true } for the items
-- that are on the list already; onClick(id, name) is what a click on an item does.
function Picker.Rows(built, query, section, listed, onClick)
  local has = function(id) return type(listed) == "table" and listed[id] end
  local rows = {}
  for _, s in ipairs(Catalog.Filter(built, query, section ~= ALL and section or nil)) do
    rows[#rows + 1] = { heading = s.key, title = L[s.label], line = "", color = HEAD, setIcon = noIcon,
      right = Util.Plural(#s.items, L["1 item"], L["%d items"]) }
    for _, it in ipairs(s.items) do
      local id = it.id
      local on = has and has(id) and true or false
      local parts = {}
      local kind = it.kind and Supplies.KIND_LABEL[it.kind]
      if kind then parts[#parts + 1] = L[kind] end
      local have = inBags(id)
      if have and have > 0 then parts[#parts + 1] = string.format(L["In your bags: %d"], have) end
      rows[#rows + 1] = {
        id = id, on = on, icon = Supplies.ItemIcon(id), title = it.name, line = table.concat(parts, DOT),
        link = "item:" .. id, tipExtra = on and L["Already on the list."] or L["Click to add it to the list."],
        right = on and ("|cff66dd66" .. L["On the list"] .. "|r") or ("+ " .. L["Add"]), -- fixed color: green for done
        color = on and GREY or qualityColor(id) or WHITE,
        onClick = onClick and function() onClick(id, it.name) end or nil,
      }
    end
  end
  return rows
end

local function build()
  local p = CreateFrame("Frame", "HearthsquareSupplyPicker", UIParent, "BackdropTemplate")
  p:SetSize(WIDTH, HEIGHT)
  p:SetFrameStrata("DIALOG")
  p:SetToplevel(true)
  p:SetClampedToScreen(true)
  p:EnableMouse(true)
  p:SetMovable(true)
  p:RegisterForDrag("LeftButton")
  p:SetScript("OnDragStart", function(self) self:StartMoving() end)
  p:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  W.DialogBackdrop(p)
  if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, "HearthsquareSupplyPicker") end

  p.title = W.Header(p, "")
  p.title:SetPoint("TOPLEFT", 16, -14)
  p.title:SetPoint("RIGHT", p, "RIGHT", -16, 0)
  p.title:SetJustifyH("LEFT")
  p.title:SetWordWrap(false)

  p.search = W.SearchBox(p, 210, L["Search items..."], function(text)
    p.query = text
    p:Fill()
  end)
  p.search:SetPoint("TOPLEFT", 16, -44)
  W.AttachHelp(p.search, L["Search items..."], L["Type a part of an item's name. The list shows only what matches."])
  p.section = W.Dropdown(p, 164, { { value = ALL, label = "Everything" } }, function(v)
    p.sectionKey = v
    p.list.offset = 0
    p:Fill()
  end)
  p.section:SetPoint("LEFT", p.search, "RIGHT", 8, 0)
  p.section:SetPoint("RIGHT", p, "RIGHT", -16, 0)

  p.card = W.Card(p)
  p.card:SetPoint("TOPLEFT", 12, -76)
  p.card:SetPoint("BOTTOMRIGHT", -12, 48)
  p.list = W.RichList(p.card.body, ROW_H)
  p.list.rightWidth = 96
  p.list.emptyText = L["No item matches."]
  p.list:SetPoint("TOPLEFT", p.card.body, "TOPLEFT", 0, 0)
  p.list:SetPoint("BOTTOMRIGHT", p.card.body, "BOTTOMRIGHT", 0, 4)

  p.done = W.Button(p, L["Done"], 90, function() p:Hide() end, "crimson")
  p.done:SetPoint("BOTTOMRIGHT", -14, 14)
  p.note = W.Text(p, "", "GameFontHighlightSmall")
  p.note:SetPoint("LEFT", p, "BOTTOMLEFT", 16, 27)
  p.note:SetPoint("RIGHT", p.done, "LEFT", -10, 0)
  p.note:SetJustifyH("LEFT")
  p.note:SetWordWrap(false)

  function p:Say(text) self.words = text or ""; self.note:SetText(self.words) end

  function p:Pick(id, name)
    local o = self.opts
    if not o then return end
    if o.list and (o.list() or {})[id] then
      self:Say(string.format(L["%s is on the list already. Right-click it there to change it."], name))
      return
    end
    local count = Catalog.DefaultCount(id)
    local ok, why = o.add(id, count)
    if not ok then self:Say(why or L["That did not work."]) return end
    self.added = (self.added or 0) + 1
    self:Say(string.format(L["Added: %s x%d"], name, count))
    self:Fill()
  end

  function p:Fill()
    local o = self.opts
    if not o then return end
    self.rows = Picker.Rows(self.built, self.query, self.sectionKey, o.list and o.list() or nil, function(id, name) self:Pick(id, name) end)
    self.list:SetData(self.rows)
  end

  p:SetScript("OnHide", function(self) self.opts = nil end)
  p:Hide()
  return p
end

-- Open the window for one list. Opening it again for another list switches it over.
function Picker:Open(opts)
  if type(opts) ~= "table" or type(opts.add) ~= "function" then return nil end
  local p = self.frame or build()
  self.frame = p
  p.opts = opts
  p.built = Catalog.Build()
  p.query, p.sectionKey, p.added = "", ALL, 0
  p.title:SetText(opts.title or L["Add consumables"])
  p.search:SetText("")
  local sections = { { value = ALL, label = "Everything" } }
  for _, s in ipairs(p.built) do sections[#sections + 1] = { value = s.key, label = s.label } end
  p.section:SetOptions(sections)
  p.section:SetValue(ALL)
  p.list.offset = 0
  p:Say(L["Click an item to add it. Click as many as you like."])
  p:Fill()
  -- beside the list it adds to: over the right half of the Hearthsquare window
  p:ClearAllPoints()
  local main = HSQ.MainWindow and HSQ.MainWindow.frame
  if type(main) == "table" and main.IsShown and main:IsShown() then
    p:SetPoint("RIGHT", main, "RIGHT", -24, -10)
  else
    p:SetPoint("CENTER", UIParent, "CENTER", 200, 0)
  end
  p:Show()
  if p.Raise then p:Raise() end
  return p
end

function Picker:Close()
  if self.frame then self.frame:Hide() end
end

-- The lists change under the open window: its ticks follow.
for _, event in ipairs({ "SUPPLIES_CHANGED", "KEEP_CHANGED", "LEDGER_CHANGED" }) do
  HSQ:On(event, function()
    local p = Picker.frame
    if p and p.opts and p:IsShown() then p:Fill() end
  end)
end
