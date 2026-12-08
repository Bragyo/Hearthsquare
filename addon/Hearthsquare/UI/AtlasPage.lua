-- The Loot Atlas's own place in the main window (the user, 2026-12-04: "it
-- could easily be overlooked, it needs its own place"). The Atlas itself stays
-- the window it is (UI/LootBrowser.lua); this page is its front door: the
-- dungeons that fit your level, your loot lists as a tally, and one button
-- into the Atlas. Every row opens the Atlas at that place or list.
local _, HSQ = ...
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util
local MainWindow = HSQ.MainWindow

local AtlasPage = {}
HSQ.AtlasPage = AtlasPage

local GAP = 10
local LIST_ICON = "Interface\\Icons\\INV_Misc_Note_01" -- a loot list, where the addon's own icons are not there
local DOT = " \194\183 "
local TILE_H = 52

---------------------------------------------------------------------------
-- What the page shows (pure, for the tests)
---------------------------------------------------------------------------
-- My level, or nil when the game does not say.
function AtlasPage.Level()
  local lvl = _G.UnitLevel and _G.UnitLevel("player")
  if Util.IsSecret(lvl) or type(lvl) ~= "number" or lvl < 1 then return nil end
  return lvl
end

local RANK = { here = 1, now = 2, next = 3, any = 4, done = 5 }

-- Every place of the Atlas for a player of this level: where I stand first,
-- then the places that fit my level, then what comes next (lowest first), then
-- places with no level, then what I have outgrown (the latest first).
--   { { name, inst, fit = "here" | "now" | "next" | "any" | "done" } }
function AtlasPage.Places(level, here)
  local out = {}
  for _, inst in ipairs(HSQ.Atlas:Instances("all")) do
    local fit = "any"
    local min = type(inst.min) == "number" and inst.min > 0 and inst.min or nil
    local max = type(inst.max) == "number" and inst.max > 0 and inst.max or min
    if inst.name == here then
      fit = "here"
    elseif level and min then
      if level < min then fit = "next" elseif level > max then fit = "done" else fit = "now" end
    end
    out[#out + 1] = { name = inst.name, inst = inst, fit = fit, min = min or 0, max = max or 0 }
  end
  table.sort(out, function(a, b)
    if RANK[a.fit] ~= RANK[b.fit] then return RANK[a.fit] < RANK[b.fit] end
    if a.fit == "done" then
      if a.max ~= b.max then return a.max > b.max end
    elseif a.min ~= b.min then
      return a.min < b.min
    end
    return a.name < b.name
  end)
  return out
end

-- How many different items of my loot lists are still to get, per place of the
-- Atlas: { [place name] = n }, and the sum over all lists (each item once).
function AtlasPage.Wanted()
  local by, seen, total = {}, {}, 0
  for _, v in ipairs(HSQ.Lists:All()) do
    for _, p in ipairs(HSQ.Lists:Places(v.key)) do
      for _, w in ipairs(p.items) do
        -- (a saved list may hold an entry that lost its item: it counts for nothing)
        if w.id and not w.got and not seen[w.id] then
          seen[w.id] = true
          total = total + 1
          if p.inst then by[p.inst.name] = (by[p.inst.name] or 0) + 1 end
        end
      end
    end
  end
  return by, total
end

-- "Level 24 to 29", "Level 60" or nil.
function AtlasPage.LevelText(p)
  if p.min <= 0 then return nil end
  if p.max <= 0 or p.max == p.min then return string.format(L["Level %d"], p.min) end
  return string.format(L["Level %d to %d"], p.min, p.max)
end

-- The small picture of a place in its row: its painting (twice as wide as
-- high) when it has one, else the middle band of its icon.
AtlasPage.THUMB_W, AtlasPage.THUMB_H = 64, 32
function AtlasPage.Thumb(tex, plate, icon)
  tex:SetSize(AtlasPage.THUMB_W, AtlasPage.THUMB_H)
  if plate and HSQ.Skin and HSQ.Skin.FitPlate then
    HSQ.Skin:FitPlate(tex, plate, AtlasPage.THUMB_W, AtlasPage.THUMB_H)
  else
    tex:SetTexture(icon)
    tex:SetTexCoord(0.07, 0.93, 0.285, 0.715)
  end
end

-- The rows of "Where to go": one per place, the ones for my level first.
function AtlasPage.PlaceRows(level, here)
  local Atlas = HSQ.Atlas
  local wanted = AtlasPage.Wanted()
  local rows = {}
  for _, p in ipairs(AtlasPage.Places(level, here)) do
    local parts = {}
    if p.fit == "here" then parts[#parts + 1] = L["You are here"]
    elseif p.fit == "now" then parts[#parts + 1] = L["Fits your level"] end
    parts[#parts + 1] = AtlasPage.LevelText(p)
    if type(p.inst.zone) == "string" and p.inst.zone ~= "" then parts[#parts + 1] = p.inst.zone end
    local want = wanted[p.name]
    if want then parts[#parts + 1] = Util.Plural(want, L["1 item on your lists"], L["%d items on your lists"]) end
    local n = p.inst.count or 0
    local name = p.name
    -- the place's painting (the one the Atlas shows on top), small, in front of its row
    local small = Atlas:Icon(p.inst)
    local plate = HSQ.Skin and HSQ.Skin.PlacePlate and HSQ.Skin:PlacePlate(p.inst.map, p.inst.name) or nil
    rows[#rows + 1] = {
      title = Atlas:DisplayName(p.inst), line = table.concat(parts, DOT), icon = small, plate = plate,
      setIcon = function(tex) AtlasPage.Thumb(tex, plate, small) end,
      right = n > 0 and Util.Plural(n, L["1 item"], L["%d items"]) or L["Not looted yet"],
      place = name, fit = p.fit, wanted = want,
      tooltip = { title = Atlas:DisplayName(p.inst), body = L["Click to open this place in the Loot Atlas."] },
      onClick = function() HSQ.LootBrowser:Open({ inst = name }) end,
    }
  end
  return rows
end

-- The rows of "Your loot lists": the Wishlist first, then my own lists.
function AtlasPage.ListRows()
  local rows = {}
  for _, v in ipairs(HSQ.Lists:All()) do
    local key = v.key
    local line
    if v.count == 0 then
      line = v.wish and L["Empty. The one list your guild sees."] or L["Empty"]
    else
      line = Util.Plural(v.count, L["1 item"], L["%d items"])
      if v.wish then line = line .. DOT .. L["Your guild sees this one"] end
    end
    rows[#rows + 1] = {
      icon = HSQ.Skin and HSQ.Skin.IconPath and HSQ.Skin:IconPath(v.wish and "star" or "checklist") or LIST_ICON,
      title = v.title, line = line, right = v.count > 0 and (v.got .. " / " .. v.count) or "", list = key,
      tooltip = { title = v.title, body = L["Click to open this list in the Loot Atlas."] },
      onClick = function() HSQ.LootBrowser:Open({ lists = true, list = key }) end,
    }
  end
  return rows
end

---------------------------------------------------------------------------
-- The page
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

local function build(f)
  local Atlas = HSQ.Atlas

  -- the painting on top (the Atlas's own "every item" scene), where there is room
  local banner = W.Picture(f, 22, "GameFontHighlight", "LEFT")
  banner:Hide()

  -- the tally
  local tiles = {
    W.StatTile(f, "dungeon", L["Dungeons"]),
    W.StatTile(f, "skull", L["Bosses"]),
    W.StatTile(f, "chest", L["Items listed"]),
    W.StatTile(f, "checklist", L["Still to get"]),
  }

  -- where to go
  local where = W.Card(f, L["Where to go"])
  local places = W.RichList(where.body, 40)
  places.rightWidth = 110
  places.emptyText = L["The Atlas knows no place yet. It fills in as you and your guild run dungeons."]

  -- my loot lists and the door into the Atlas
  local mine = W.Card(f, L["Your loot lists"])
  local lists = W.RichList(mine.body, 40)
  lists.rightWidth = 60
  local open = W.Button(mine.body, L["Open the Loot Atlas"], 180, function() HSQ.LootBrowser:Open() end, "crimson")
  open:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(open, L["Loot Atlas"], L["Browse every dungeon and raid, see what each boss drops, and add items to your Wishlist."])

  HSQ.Help:Anchor("lootatlas.tiles", tiles[1])
  HSQ.Help:Anchor("lootatlas.places", where)
  HSQ.Help:Anchor("lootatlas.lists", mine)
  HSQ.Help:Anchor("lootatlas.open", open)

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- the painting, when the page is tall enough for it and the rest
    local used = 0
    local art = HSQ.Skin and HSQ.Skin.Scene and HSQ.Skin:Scene("allitems")
    local bh = W.BannerHeight(w)
    if art and h >= bh + 8 + TILE_H + GAP + 190 then
      banner:ClearAllPoints()
      banner:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
      banner:SetSize(w, bh)
      banner:SetArt({ path = art, natural = 2, focus = 0.5 }, w - 2, bh - 2,
        L["Every dungeon, boss by boss. See what to run next."])
      banner:Show()
      used = bh + 8
    else
      banner:Hide()
    end
    local tw = math.floor((w - 3 * GAP) / 4)
    for i, t in ipairs(tiles) do place(t, f, (i - 1) * (tw + GAP), used, tw, TILE_H) end
    local top = used + TILE_H + GAP
    local rest = h - top
    local leftW = math.floor((w - GAP) * 0.58)
    local rightW = w - leftW - GAP
    place(where, f, 0, top, leftW, rest)
    place(mine, f, leftW + GAP, top, rightW, rest)
    places:ClearAllPoints()
    places:SetPoint("TOPLEFT", where.body, "TOPLEFT", 0, 0)
    places:SetPoint("BOTTOMRIGHT", where.body, "BOTTOMRIGHT", 0, 4)
    lists:ClearAllPoints()
    lists:SetPoint("TOPLEFT", mine.body, "TOPLEFT", 0, 0)
    lists:SetPoint("BOTTOMRIGHT", mine.body, "BOTTOMRIGHT", 0, 34)
    if places.empty then
      places.empty:SetWidth(math.max(40, leftW - 40))
      places.empty:SetWordWrap(true)
    end
  end
  f:SetScript("OnSizeChanged", layout)

  function f.Refresh()
    layout()
    local n, bosses, items = Atlas:Counts()
    local _, left = AtlasPage.Wanted()
    tiles[1]:Set(n)
    tiles[2]:Set(bosses)
    tiles[3]:Set(items)
    tiles[4]:Set(left)
    local cur = Atlas:Current()
    places:SetData(AtlasPage.PlaceRows(AtlasPage.Level(), cur))
    lists:SetData(AtlasPage.ListRows())
  end

  for _, ev in ipairs({ "LISTS_CHANGED", "FINDER_CHANGED", "ATLAS_CHANGED", "ATLAS_NAMES", "LEDGER_CHANGED" }) do
    HSQ:On(ev, function() if f:IsVisible() then f.Refresh() end end)
  end
  f.places, f.lists, f.tiles, f.openBtn, f.banner = places, lists, tiles, open, banner
end

MainWindow:RegisterSection({
  id = "lootatlas", order = 61, icon = "Interface\\Icons\\INV_Misc_Book_09",
  label = "Loot Atlas", line = "Every dungeon boss by boss, and your loot lists",
  build = build, onShow = function(body) body.Refresh() end,
})
