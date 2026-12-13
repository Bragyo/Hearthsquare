-- Talents on screen: the Talents tab of a character page (docs/TALENTS-PLAN.md; the
-- design is docs/talents-mockup.html). Guild/Talents.lua says what a build is; this file
-- only draws:
--   TalentsView.New(parent)       the view: a heading, the trees side by side, a foot line
--   view:Set(build, opts)         opts: name (whose build), mine (my own page), class
--   TalentsView.Fit(w, h, trees)  how big a talent is drawn so that every tree fits
--   TalentsView.Art(class)        the painting behind the trees
-- Behind the trees stands the painting the game's own talent window shows for the class
-- (three pictures side by side, one behind each tree); for an unknown class a dark field.
-- A talent with all its points has a gold edge and number, one with some points a green
-- one, one without points is grey. Pointing at a talent shows the game's tooltip of its
-- spell; shift-click links it in chat.
local _, HSQ = ...
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

local TalentsView = {}
HSQ.TalentsView = TalentsView

local HEAD_H = 24      -- the build's name and points
local TREE_HEAD_H = 26 -- a tree's name, its points, a rule
local FOOT_H = 24
local FOOT_MINE = 40   -- my own page: two lines on whether I share them, and the Privacy button
local GAP = 24         -- between two trees
local ICON_MAX, ICON_MIN = 30, 14
local SPACE_X, SPACE_Y = 7, 9 -- between two talents
local PAD_X = 8        -- from the painting's edge to the first and the last tree
local FIELD_UP = 4     -- the painting begins this far above the trees' names
local DOWN = 2         -- the trees stand this far under the heading
local ART_SHADE = 0.18 -- how much the painting is darkened, so that the talents read well
local GLOW = 0.42      -- the class colour at the top of a field without a painting

-- (the game's own talent colours: they mean the same in every look of Hearthsquare)
local FULL = { 1, 0.82, 0 }
local PART = { 0.25, 0.9, 0.25 }
local NONE = { 0.6, 0.55, 0.45 }
TalentsView.COLORS = { full = FULL, part = PART, none = NONE }
local WHITE = { 1, 1, 1 }

-- The classes of Forever. Each has a painting in the game's own talent window: the
-- game's picture "talent-background-<class>", three pictures side by side, one a tree.
local PAINTED = { WARRIOR = true, PALADIN = true, HUNTER = true, ROGUE = true, PRIEST = true,
  SHAMAN = true, MAGE = true, WARLOCK = true, DRUID = true }

local function ink(fs, parent, role)
  if HSQ.Skin and fs.SetTextColor then fs:SetTextColor(HSQ.Skin:Color(parent, role)) end
end

local function num(v) return type(v) == "number" and v == v and v or nil end

-- How big a talent is drawn: every tree gets the same width, the talents the same size.
-- foot: the height kept free under the trees (the usual foot line when not given).
-- Returns icon, stepX, stepY, treeW, gap (whole numbers).
function TalentsView.Fit(w, h, trees, foot)
  local n = math.max(1, #trees)
  local cols, rows = 1, 1
  for _, t in ipairs(trees) do cols, rows = math.max(cols, t.cols), math.max(rows, t.rows) end
  local gap = n > 1 and GAP or 0
  local treeW = math.floor((w - gap * (n - 1)) / n)
  if treeW < cols * (ICON_MIN + 2) then
    gap = n > 1 and 8 or 0
    treeW = math.floor((w - gap * (n - 1)) / n)
  end
  local byWidth = math.floor((treeW + SPACE_X) / cols) - SPACE_X
  -- (under the last row: room for its number, which hangs over the picture's corner)
  local room = h - HEAD_H - TREE_HEAD_H - (foot or FOOT_H) - DOWN - 8
  local byHeight = math.floor((room + SPACE_Y) / rows) - SPACE_Y
  local icon = math.max(ICON_MIN, math.min(ICON_MAX, byWidth, byHeight))
  return icon, icon + SPACE_X, icon + SPACE_Y, treeW, gap
end

-- The painting of a class, as the game knows it: { name, file, l, r, t, b, w, h } (its
-- place in its file, its size). nil for an unknown class or when the game has no such
-- picture: the trees then stand on a dark field.
function TalentsView.Art(class)
  if type(class) ~= "string" or not PAINTED[class] then return nil end
  local get = _G.C_Texture and _G.C_Texture.GetAtlasInfo
  if not get then return nil end
  local name = "talent-background-" .. string.lower(class)
  local ok, info = pcall(get, name)
  if not ok or type(info) ~= "table" then return nil end
  local file = info.file or info.filename
  local l, r, t, b = num(info.leftTexCoord), num(info.rightTexCoord), num(info.topTexCoord), num(info.bottomTexCoord)
  if not (file and l and r and t and b and r > l and b > t) then return nil end
  return { name = name, file = file, l = l, r = r, t = t, b = b, w = num(info.width) or 0, h = num(info.height) or 0 }
end

-- The part of a painting that fills a field of w by h without being squeezed: its
-- middle, cut at the sides or at top and bottom. part, parts: the painting holds
-- `parts` pictures side by side and this is the part-th of them.
-- Returns left, right, top, bottom (as SetTexCoord takes them).
function TalentsView.Cut(art, w, h, part, parts)
  parts = math.max(1, math.floor(num(parts) or 1))
  part = math.max(1, math.min(parts, math.floor(num(part) or 1)))
  local step = (art.r - art.l) / parts
  local l = art.l + (part - 1) * step
  local r, t, b = l + step, art.t, art.b
  local pw, ph = (art.w or 0) / parts, art.h or 0
  if w > 0 and h > 0 and pw > 0 and ph > 0 then
    local want, have = w / h, pw / ph
    if want < have then
      local cut = (r - l) * (1 - want / have) / 2
      l, r = l + cut, r - cut
    elseif want > have then
      local cut = (b - t) * (1 - have / want) / 2
      t, b = t + cut, b - cut
    end
  end
  return l, r, t, b
end

local function stateOf(node)
  if node.rank <= 0 then return "none" end
  return node.rank >= node.max and "full" or "part"
end
TalentsView.StateOf = stateOf

local function spellName(id)
  if not id or id <= 0 then return nil end
  local get = _G.C_Spell and _G.C_Spell.GetSpellName
  local ok, name = pcall(function() return get and get(id) end)
  if ok and type(name) == "string" and not Util.IsSecret(name) and name ~= "" then return name end
  return nil
end

local function spellIcon(id)
  if id and id > 0 and _G.C_Spell and _G.C_Spell.GetSpellTexture then
    local ok, tex = pcall(_G.C_Spell.GetSpellTexture, id)
    if ok and tex and not Util.IsSecret(tex) then return tex end
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- What a talent's tooltip says, as rows of { text, tone }: for the tests, and for a
-- spell the game does not know.
function TalentsView.TipLines(node, tree)
  local rows = { { spellName(node.spell) or L["Talent"], "title" } }
  rows[#rows + 1] = { string.format(L["Rank %d of %d"], node.rank, node.max), stateOf(node) }
  if tree and tree.name then rows[#rows + 1] = { tree.name, "soft" } end
  return rows
end

local function showTip(self)
  local node = self.node
  if not node then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  local shown = false
  if node.spell > 0 and GameTooltip.SetSpellByID then
    shown = pcall(GameTooltip.SetSpellByID, GameTooltip, node.spell) and true or false
  end
  local rows = TalentsView.TipLines(node, self.tree)
  if not shown then GameTooltip:SetText(rows[1][1], 1, 0.82, 0) end
  local c = TalentsView.COLORS[stateOf(node)]
  GameTooltip:AddLine(rows[2][1], c[1], c[2], c[3])
  GameTooltip:Show()
end

local function clickNode(self)
  local node = self.node
  if not (node and node.spell > 0 and IsShiftKeyDown and IsShiftKeyDown()) then return end
  local get = _G.C_Spell and _G.C_Spell.GetSpellLink
  local ok, link = pcall(function() return get and get(node.spell) end)
  if ok and type(link) == "string" then Util.InsertLink(link) end
end

local function makeNode(parent)
  local b = CreateFrame("Button", nil, parent)
  b.edge = b:CreateTexture(nil, "BACKGROUND")
  b.edge:SetAllPoints()
  b.icon = b:CreateTexture(nil, "ARTWORK")
  b.icon:SetPoint("TOPLEFT", 1, -1)
  b.icon:SetPoint("BOTTOMRIGHT", -1, 1)
  b.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  b.plate = b:CreateTexture(nil, "ARTWORK", nil, 1) -- over the picture, under the number
  b.plate:SetColorTexture(HSQ.Skin:Role("shade", 0.9))
  b.rank = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  b.rank:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 4, -5)
  b.rank:SetJustifyH("RIGHT")
  b.plate:SetPoint("TOPLEFT", b.rank, "TOPLEFT", -2, 1)
  b.plate:SetPoint("BOTTOMRIGHT", b.rank, "BOTTOMRIGHT", 1, -1)
  b:SetScript("OnEnter", showTip)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  b:SetScript("OnClick", clickNode)
  return b
end

local function makeTreeHead(parent)
  local h = CreateFrame("Frame", nil, parent)
  h:SetHeight(TREE_HEAD_H - 6)
  -- (it stands on the painting or on the dark field: light words in every look)
  if HSQ.Skin and HSQ.Skin.MarkDark then HSQ.Skin:MarkDark(h) end
  h.name = W.Text(h, "", "GameFontNormal")
  h.name:SetPoint("LEFT", 0, 2)
  h.name:SetWordWrap(false)
  ink(h.name, h, "heading")
  h.points = W.Text(h, "", "GameFontHighlight", "RIGHT")
  h.points:SetPoint("RIGHT", 0, 2)
  h.name:SetPoint("RIGHT", h.points, "LEFT", -6, 0)
  h.rule = W.Divider(h)
  h.rule:SetPoint("BOTTOMLEFT", 0, 0)
  h.rule:SetPoint("BOTTOMRIGHT", 0, 0)
  return h
end

local function makeLink(parent)
  local t = parent:CreateTexture(nil, "BORDER")
  return t
end

local function take(self, kind, make)
  local p = self.pools[kind]
  if not p then
    p = { items = {}, used = 0 }
    self.pools[kind] = p
  end
  p.used = p.used + 1
  local item = p.items[p.used]
  if not item then
    item = make(self)
    p.items[p.used] = item
  end
  item:ClearAllPoints()
  item:Show()
  return item
end

local function resetPools(self)
  for _, p in pairs(self.pools) do
    for i = 1, #p.items do p.items[i]:Hide() end
    p.used = 0
  end
end

local function makeArt(parent)
  return parent:CreateTexture(nil, "BACKGROUND", nil, 3)
end

-- The field behind the trees, from under the heading down to the foot: the class's
-- painting (a picture a tree when there are three trees, as in the game's own window),
-- else a dark field with a glow in the class colour, else a plain dark field.
-- Returns what it shows ("art", "class", "plain") and how many pictures.
local function drawField(self, w, h, foot, trees, fit)
  local top = HEAD_H - FIELD_UP
  local fieldH = math.max(1, h - top - foot - 2)
  self.fieldEdge:ClearAllPoints()
  self.fieldEdge:SetPoint("TOPLEFT", self, "TOPLEFT", 0, -top)
  self.fieldEdge:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, foot)
  self.fieldEdge:Show()
  self.fieldBase:Show()
  local class = self.opts and self.opts.class
  local art = TalentsView.Art(class)
  if art then
    local parts = #trees == 3 and 3 or 1
    local step = fit.treeW + fit.gap
    local half = math.floor(fit.gap / 2)
    for i = 1, parts do
      -- each picture runs from the middle of the gap before its tree to the middle of the gap after it
      local x1 = i == 1 and 1 or (PAD_X + (i - 1) * step - half)
      local x2 = i == parts and (w - 1) or (PAD_X + i * step - half)
      local pic = take(self, "art", makeArt)
      pic:SetTexture(art.file)
      pic:SetTexCoord(TalentsView.Cut(art, x2 - x1, fieldH, i, parts))
      pic:SetSize(math.max(1, x2 - x1), fieldH)
      pic:SetPoint("TOPLEFT", self, "TOPLEFT", x1, -(top + 1))
    end
    self.fieldGlow:Hide()
    self.fieldShade:Show()
    return "art", parts
  end
  self.fieldShade:Hide()
  local c = type(class) == "string" and _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
  local glow = self.fieldGlow
  if c and num(c.r) and num(c.g) and num(c.b) and glow.SetGradient and _G.CreateColor
    and pcall(glow.SetGradient, glow, "VERTICAL", _G.CreateColor(c.r, c.g, c.b, 0), _G.CreateColor(c.r, c.g, c.b, GLOW)) then
    glow:Show()
    return "class", 0
  end
  glow:Hide()
  return "plain", 0
end

-- The words above and under the trees, and what to say when there are none.
-- Returns { title, points, side, note, foot, state, empty }.
function TalentsView.Words(build, opts)
  opts = opts or {}
  local T = HSQ.Talents
  local who = opts.name or ""
  local out = {}
  if opts.mine then
    out.state = T:MayShare() and L["Your talents are shared with everybody who may see your page."]
      or (HSQ.Privacy:Wants("talents") and L["Your talents are not shared yet. Sharing starts once you have read the news of this version."]
        or L["Your talents are not shared."])
  end
  if type(build) ~= "table" or build.off then
    if opts.mine then out.empty = L["The game gave no talents to read. Type /hsq talents to see why."]
    elseif build and build.off then out.empty = string.format(L["%s keeps their talents private."], who)
    else out.empty = string.format(L["No talents to show yet. They appear once %s uses Hearthsquare 1.1.0 or newer and shares them."], who) end
    return out
  end
  local name, points, total, trees = T.Summary(build)
  out.trees = trees
  out.total = total
  out.title = total > 0 and name or L["No points spent yet."]
  out.points = total > 0 and points or ""
  out.side = Util.Plural(total, L["1 point spent"], L["%d points spent"])
  out.foot = L["Point at a talent to read it. Shift-click to link it in chat."]
  out.build = build.g == 2 and L["Secondary build"] or L["Primary build"]
  return out
end

local function layout(self)
  local build, opts = self.build, self.opts
  resetPools(self)
  local words = TalentsView.Words(build, opts)
  self.words = words
  self.shown = { trees = 0, nodes = 0, links = 0 }
  local w, h = num(self:GetWidth()) or 0, num(self:GetHeight()) or 0
  local showTrees = words.trees ~= nil and w > 60

  self.empty:SetShown(words.empty ~= nil)
  self.empty:SetText(words.empty or "")
  self.title:SetText(words.title or "")
  self.points:SetText(words.points or "")
  self.side:SetText(words.side or "")
  -- my own page: whether I share them, and the way to the switch
  self.state:SetText(words.state or "")
  self.privacy:SetShown(words.state ~= nil)
  self.foot:SetText(words.state and "" or (words.foot or ""))
  self.kind:SetText(words.build or "")
  local foot = words.state and FOOT_MINE or FOOT_H
  self.rule:ClearAllPoints()
  self.rule:SetPoint("BOTTOMLEFT", 0, foot - 4)
  self.rule:SetPoint("BOTTOMRIGHT", 0, foot - 4)
  if not showTrees then
    self.fieldEdge:Hide(); self.fieldBase:Hide(); self.fieldGlow:Hide(); self.fieldShade:Hide()
    return
  end

  local icon, stepX, stepY, treeW, gap = TalentsView.Fit(w - 2 * PAD_X, h, words.trees, foot)
  self.fit = { icon = icon, stepX = stepX, stepY = stepY, treeW = treeW, gap = gap }
  self.shown.back, self.shown.pictures = drawField(self, w, h, foot, words.trees, self.fit)
  for i, tree in ipairs(words.trees) do
    local left = PAD_X + (i - 1) * (treeW + gap)
    local head = take(self, "head", makeTreeHead)
    head:SetPoint("TOPLEFT", self, "TOPLEFT", left, -(HEAD_H + DOWN))
    head:SetWidth(treeW)
    head.name:SetText(tree.name)
    head.points:SetText(tostring(tree.points))
    self.shown.trees = self.shown.trees + 1
    -- the tree stands in the middle of its column
    local used = tree.cols * stepX - SPACE_X
    local x0 = left + math.max(0, math.floor((treeW - used) / 2))
    local y0 = -(HEAD_H + TREE_HEAD_H + DOWN)
    local at = {}
    for _, node in ipairs(tree.nodes) do
      local b = take(self, "node", makeNode)
      local x, y = x0 + (node.col - 1) * stepX, y0 - (node.row - 1) * stepY
      b:SetSize(icon, icon)
      b:SetPoint("TOPLEFT", self, "TOPLEFT", x, y)
      -- the coloured edge: two pixels on a big picture, one on a small one
      local edge = icon >= 24 and 2 or 1
      b.icon:ClearAllPoints()
      b.icon:SetPoint("TOPLEFT", edge, -edge)
      b.icon:SetPoint("BOTTOMRIGHT", -edge, edge)
      local state = stateOf(node)
      local c = TalentsView.COLORS[state]
      b.node, b.tree, b.state = node, tree, state
      b.edge:SetColorTexture(c[1], c[2], c[3], state == "none" and 0.7 or 1)
      b.icon:SetTexture(spellIcon(node.spell))
      if b.icon.SetDesaturated then b.icon:SetDesaturated(state == "none") end
      b.icon:SetAlpha(state == "none" and 0.55 or 1)
      b.rank:SetText(node.rank .. "/" .. node.max)
      b.rank:SetTextColor(c[1], c[2], c[3])
      at[node] = { x = x, y = y }
      self.shown.nodes = self.shown.nodes + 1
    end
    -- a line from a talent to the one it leads to: straight in one column or row, else
    -- along the first talent's row and then up or down the second one's column
    local half = math.floor(icon / 2)
    local function bar(c, x, top, bw, bh)
      local line = take(self, "link", makeLink)
      line:SetColorTexture(c[1], c[2], c[3], 0.9)
      line:SetSize(math.max(1, bw), math.max(1, bh))
      line:SetPoint("TOPLEFT", self, "TOPLEFT", x, top)
    end
    for _, link in ipairs(tree.links) do
      local a, b = at[link.from], at[link.to]
      local c = link.from.rank > 0 and link.to.rank > 0 and FULL or NONE
      if a and b and link.from.col == link.to.col and link.from.row ~= link.to.row then
        local top, bottom = math.max(a.y, b.y) - icon, math.min(a.y, b.y)
        bar(c, a.x + half - 1, top, 2, top - bottom)
        self.shown.links = self.shown.links + 1
      elseif a and b and link.from.row == link.to.row and link.from.col ~= link.to.col then
        local l, r = math.min(a.x, b.x) + icon, math.max(a.x, b.x)
        bar(c, l, a.y - half + 1, r - l, 2)
        self.shown.links = self.shown.links + 1
      elseif a and b then
        local midX, midY = b.x + half, a.y - half
        if b.x > a.x then bar(c, a.x + icon, midY + 1, midX - (a.x + icon) + 1, 2)
        else bar(c, midX - 1, midY + 1, a.x - midX + 1, 2) end
        if b.y < a.y then bar(c, midX - 1, midY + 1, 2, (midY + 1) - b.y)
        else bar(c, midX - 1, b.y - icon, 2, (b.y - icon) - (midY - 1)) end
        self.shown.links = self.shown.links + 1
        self.shown.bent = (self.shown.bent or 0) + 1
      end
    end
  end
end

function TalentsView.New(parent)
  local v = CreateFrame("Frame", nil, parent)
  v.pools = {}
  v.title = W.Text(v, "", "GameFontNormal")
  v.title:SetPoint("TOPLEFT", 2, -2)
  ink(v.title, v, "heading")
  v.points = W.Text(v, "", "GameFontHighlight")
  v.points:SetPoint("LEFT", v.title, "RIGHT", 10, 0)
  v.side = W.Text(v, "", "GameFontDisableSmall", "RIGHT")
  v.side:SetPoint("TOPRIGHT", -2, -4)
  ink(v.side, v, "muted")
  v.rule = W.Divider(v)
  v.rule:SetPoint("BOTTOMLEFT", 0, FOOT_H - 4)
  v.rule:SetPoint("BOTTOMRIGHT", 0, FOOT_H - 4)
  -- which of the two builds it is: in the heading, left of the points spent
  v.kind = W.Text(v, "", "GameFontDisableSmall", "RIGHT")
  v.kind:SetPoint("RIGHT", v.side, "LEFT", -14, 0)
  ink(v.kind, v, "muted")
  v.foot = W.Text(v, "", "GameFontDisableSmall")
  v.foot:SetPoint("BOTTOMLEFT", 2, 3)
  v.foot:SetPoint("BOTTOMRIGHT", -2, 3)
  v.foot:SetWordWrap(false)
  ink(v.foot, v, "muted")
  -- my own page: do I share them, and the switch
  v.privacy = W.Button(v, L["Privacy"], 84, function()
    if HSQ.MainWindow and HSQ.MainWindow.OpenSettings then HSQ.MainWindow:OpenSettings("privacy", "share.talents") end
  end)
  v.privacy:SetPoint("BOTTOMRIGHT", 0, 4)
  v.privacy:Hide()
  -- (up to two lines: the sentence is long in some languages)
  v.state = W.Text(v, "", "GameFontDisableSmall")
  v.state:SetPoint("BOTTOMLEFT", 2, 4)
  v.state:SetPoint("BOTTOMRIGHT", v.privacy, "BOTTOMLEFT", -8, 0)
  v.state:SetWordWrap(true)
  v.state:SetJustifyV("BOTTOM")
  if v.state.SetMaxLines then v.state:SetMaxLines(2) end
  ink(v.state, v, "muted")
  v.empty = W.Text(v, "", "GameFontHighlight", "CENTER")
  v.empty:SetPoint("LEFT", 20, 10)
  v.empty:SetPoint("RIGHT", -20, 10)
  v.empty:SetWordWrap(true)
  ink(v.empty, v, "muted")
  v.empty:Hide()
  -- the field behind the trees: a thin line around it, a dark ground, on it the class's
  -- painting (drawn in layout) under a light shade, or a glow in the class colour
  v.fieldEdge = v:CreateTexture(nil, "BACKGROUND", nil, 0)
  v.fieldEdge:SetColorTexture(HSQ.Skin:Role("trimLine", 0.9))
  local function inField(sub)
    local t = v:CreateTexture(nil, "BACKGROUND", nil, sub)
    t:SetPoint("TOPLEFT", v.fieldEdge, "TOPLEFT", 1, -1)
    t:SetPoint("BOTTOMRIGHT", v.fieldEdge, "BOTTOMRIGHT", -1, 1)
    return t
  end
  v.fieldBase = inField(1)
  v.fieldBase:SetColorTexture(HSQ.Skin:Role("panel", 1))
  v.fieldGlow = inField(2)
  v.fieldGlow:SetColorTexture(WHITE[1], WHITE[2], WHITE[3], 1)
  v.fieldShade = inField(4)
  v.fieldShade:SetColorTexture(HSQ.Skin:Role("shade", ART_SHADE))
  v.fieldEdge:Hide(); v.fieldBase:Hide(); v.fieldGlow:Hide(); v.fieldShade:Hide()

  function v:Set(build, opts)
    self.build, self.opts = build, opts or {}
    layout(self)
  end
  v:SetScript("OnSizeChanged", function(self) if self.opts then layout(self) end end)
  return v
end
