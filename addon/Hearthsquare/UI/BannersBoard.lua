-- The war map of Banners over Azeroth: the game's own two continent maps with a soft
-- border around every land in the color of its army, the roads, boats, zeppelins and the
-- tram, a castle on every city, and on each land a living figure and a banner with the
-- number of armies. It draws what it is given and says what is clicked; it knows no turns.
--
--   local b = HSQ.BannersBoard.New(parent, scale)   b.frame: D.W x D.H times scale
--   b:Show(view, races)          the state of the war (game.view())
--   b:Mark(from, targets, to)    the land picked, the lands it can go to ({ [id] = "attack"|"march" }), the one chosen
--   b:Chances({ [id] = percent } or nil)   a plate under the banner of a land: the chance to take it
--   b:March(from, to, race, seconds, done)   soldiers on the real road (through `through`, own lands)
--   b.onClick(id), b.onHover(id or nil); b:Tick(dt)
local _, HSQ = ...
local Board = {}
Board.__index = Board
HSQ.BannersBoard = Board
local D, K, Stage = HSQ.BannersData, HSQ.WarKit, HSQ.BannersStage

local MEDIA = "Interface\\AddOns\\Hearthsquare\\Media\\War\\"
local SPOT_X, SPOT_Y = -14, 18 -- where a figure stands, from the middle of its land
local BANNER_X, BANNER_Y = { soldier = 19, rider = 24, machine = 30 }, 2 -- its banner hangs clear of it
local PLATE_Y, PLATE_W, PLATE_H = 31, 46, 20 -- the chance to take a land, under its banner

-- The color of each army, far enough apart to tell on the map
Board.COLOR = {
  human = { 0.16, 0.40, 0.86 }, dwarf = { 0.90, 0.46, 0.08 }, nightelf = { 0.52, 0.24, 0.80 }, gnome = { 0.90, 0.38, 0.66 },
  orc = { 0.80, 0.13, 0.10 }, troll = { 0.06, 0.62, 0.64 }, tauren = { 0.84, 0.70, 0.16 }, undead = { 0.13, 0.56, 0.24 },
}
Board.WILD = { 0.43, 0.39, 0.35 }

-- A soldier is 1 army, a rider 5, a war machine 10: the biggest piece of an army stands on the map.
function Board.Kind(armies) return armies >= 10 and "machine" or armies >= 5 and "rider" or "soldier" end

---------------------------------------------------------------------------
-- Ways between lands
---------------------------------------------------------------------------
local ways -- [a][b] = list of points between, from a's side
local function spot(id) local z = D.ZONES[id]; return { z.x + SPOT_X, z.y + SPOT_Y + 6 } end
local function roads()
  if ways then return ways end
  ways = {}
  local function add(a, b, points)
    ways[a] = ways[a] or {}; ways[b] = ways[b] or {}
    if ways[a][b] then return end
    local back = {}
    for i = #points, 1, -1 do back[#back + 1] = points[i] end
    ways[a][b], ways[b][a] = points, back
  end
  for _, r in ipairs(D.ROADS) do add(r[1], r[2], { { r[3], r[4] } }) end
  for _, r in ipairs(D.ROUTES) do
    local points = {}
    for i = 1, #r[4], 2 do points[#points + 1] = { r[4][i], r[4][i + 1] } end
    add(r[1], r[2], points)
  end
  return ways
end
Board.Roads = roads

-- The lands an army crosses from one of its lands to another (both ends counted), or nil.
function Board.Route(pos, from, to)
  if from == to then return { from } end
  local w, owner = roads(), pos[from] and pos[from].owner
  local came, queue = { [from] = from }, { from }
  for _, id in ipairs(queue) do
    for nextId in pairs(w[id] or {}) do
      if not came[nextId] and pos[nextId] and (nextId == to or pos[nextId].owner == owner) then
        came[nextId] = id
        if nextId == to then
          local out, at = { to }, to
          while at ~= from do at = came[at]; table.insert(out, 1, at) end
          return out
        end
        queue[#queue + 1] = nextId
      end
    end
  end
end

function Board.Path(lands)
  local out = { spot(lands[1]) }
  for i = 2, #lands do
    for _, p in ipairs(roads()[lands[i - 1]] and roads()[lands[i - 1]][lands[i]] or {}) do out[#out + 1] = p end
    out[#out + 1] = spot(lands[i])
  end
  return out
end

---------------------------------------------------------------------------
-- Map places
---------------------------------------------------------------------------
local function part(i)
  local P, prev = D.PARTS[i], D.PARTS[i - 1]
  local out = { map = P.map, x = P.x, y = P.y, at = P.at, left = P.at * D.S, right = (P.at + P.w) * D.S }
  if prev then out.fadeTo = math.min(out.right, (prev.at + prev.w) * D.S) end
  return out
end

-- Board units to the game's map: which continent, and where on it (0 to 1).
function Board.ToMap(bx, by)
  local second = part(2)
  local P = D.PARTS[bx < (second.left + (second.fadeTo or second.left)) / 2 and 1 or 2]
  return P.map, (bx / D.S + P.x - P.at) / 1002, (by / D.S + P.y) / 668, P
end

local function num(v) return type(v) == "number" and not HSQ.Util.IsSecret(v) end

-- The pieces of the game's map tiles for one continent, cut to the part that shows, its
-- left edge fading in where it lies over the other continent.
function Board.Tiles(p, layer, textures)
  local out = {}
  if type(layer) ~= "table" or type(textures) ~= "table" then return out end
  local lw, lh, tw, th = layer.layerWidth, layer.layerHeight, layer.tileWidth, layer.tileHeight
  if not (num(lw) and num(lh) and num(tw) and num(th)) or lw <= 0 or lh <= 0 or tw <= 0 or th <= 0 then return out end
  local S, H = D.S, D.H
  local kx, ky = 1002 / lw, 668 / lh
  local cols, rows = math.ceil(lw / tw), math.ceil(lh / th)
  local segs = p.fadeTo and p.fadeTo > p.left and { { p.left, p.fadeTo, true }, { p.fadeTo, p.right } } or { { p.left, p.right } }
  for r = 1, rows do for c = 1, cols do
    local file = textures[(r - 1) * cols + c]
    if file then
      local x0, y0 = ((c - 1) * tw * kx - p.x + p.at) * S, ((r - 1) * th * ky - p.y) * S
      local x1, y1 = x0 + tw * kx * S, y0 + th * ky * S
      for _, seg in ipairs(segs) do
        local ax, bx, ay, by = math.max(x0, seg[1]), math.min(x1, seg[2]), math.max(y0, 0), math.min(y1, H)
        if bx - ax > 0.01 and by - ay > 0.01 then
          local fade = seg[3] and (seg[2] - seg[1]) or nil
          out[#out + 1] = { file = file, x0 = ax, y0 = ay, x1 = bx, y1 = by,
            u0 = (ax - x0) / (x1 - x0), u1 = (bx - x0) / (x1 - x0), v0 = (ay - y0) / (y1 - y0), v1 = (by - y0) / (y1 - y0),
            a0 = fade and (ax - seg[1]) / fade or 1, a1 = fade and (bx - seg[1]) / fade or 1 }
        end
      end
    end
  end end
  return out
end

-- Draws the game's map on a frame, `x, y` of the map at its top left corner. Used by the
-- board, and by the Game Hall for its wide picture.
function Board.DrawMap(frame, x, y)
  local M, n = _G.C_Map, 0
  if not (M and M.GetMapArtLayers and M.GetMapArtLayerTextures) then return 0 end
  for i = 1, #D.PARTS do
    local p = part(i)
    local ok, layers = pcall(M.GetMapArtLayers, p.map)
    local ok2, textures = pcall(M.GetMapArtLayerTextures, p.map, 1)
    for _, t in ipairs(ok and ok2 and type(layers) == "table" and Board.Tiles(p, layers[1], textures) or {}) do
      local tex = frame:CreateTexture(nil, "BACKGROUND", nil, i - 1)
      tex:SetTexture(t.file, nil, nil, "TRILINEAR")
      tex:SetTexCoord(t.u0, t.u1, t.v0, t.v1)
      tex:SetPoint("TOPLEFT", frame, "TOPLEFT", t.x0 - (x or 0), -(t.y0 - (y or 0)))
      tex:SetSize(t.x1 - t.x0, t.y1 - t.y0)
      if (t.a0 < 1 or t.a1 < 1) and type(_G.CreateColor) == "function" then
        pcall(tex.SetGradient, tex, "HORIZONTAL", _G.CreateColor(1, 1, 1, t.a0), _G.CreateColor(1, 1, 1, t.a1))
      end
      n = n + 1
    end
  end
  return n
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function sheet(fr, name, x, y, layer, sub)
  local P = D.PIECES[name]
  local t = fr:CreateTexture(nil, layer, nil, sub or 0)
  t:SetTexture(MEDIA .. "pieces" .. P[1], nil, nil, "TRILINEAR")
  t:SetTexCoord(P[2], P[3], P[4], P[5])
  t:SetSize(P[6], P[7])
  t:SetPoint("CENTER", fr, "TOPLEFT", x, -y)
  return t
end
Board.Piece = sheet

local function border(fr, z, sub)
  local b = z.border
  local t = fr:CreateTexture(nil, "BACKGROUND", nil, sub)
  t:SetTexture(MEDIA .. "borders" .. b[1], nil, nil, "TRILINEAR")
  t:SetTexCoord(b[2], b[3], b[4], b[5])
  t:SetPoint("TOPLEFT", fr, "TOPLEFT", b[6], -b[7])
  t:SetSize(b[8], b[9])
  return t
end

local function line(fr, x0, y0, x1, y1, thick, sub)
  if not fr.CreateLine then return nil end
  local l = fr:CreateLine(nil, "ARTWORK", nil, sub)
  l:SetThickness(thick)
  l:SetStartPoint("TOPLEFT", fr, x0, -y0)
  l:SetEndPoint("TOPLEFT", fr, x1, -y1)
  return l
end

-- fixed color: the lines of the ways over water, on the game's map
local ROUTE = { boat = { 0.91, 0.96, 1.0 }, zeppelin = { 1.0, 0.82, 0.63 }, tram = { 1.0, 0.85, 0.54 } }
local function dash(fr, x0, y0, x1, y1, c)
  local under, over = line(fr, x0, y0, x1, y1, 6, 1), line(fr, x0, y0, x1, y1, 2.8, 2)
  if not under then return end
  under:SetColorTexture(0.11, 0.06, 0.02, 0.5) -- fixed color: brown under the light line
  over:SetColorTexture(c[1], c[2], c[3], 1)
end

local function routes(fr)
  for _, r in ipairs(D.ROUTES) do
    local pts, total, at = r[4], 0, { 0 }
    local n = math.floor(#pts / 2)
    for i = 2, n do
      total = total + math.sqrt((pts[2 * i - 1] - pts[2 * i - 3]) ^ 2 + (pts[2 * i] - pts[2 * i - 2]) ^ 2)
      at[i] = total
    end
    local function point(d)
      for i = 2, n do
        if d <= at[i] or i == n then
          local k = at[i] > at[i - 1] and math.min(1, (d - at[i - 1]) / (at[i] - at[i - 1])) or 0
          return pts[2 * i - 3] + (pts[2 * i - 1] - pts[2 * i - 3]) * k, pts[2 * i - 2] + (pts[2 * i] - pts[2 * i - 2]) * k
        end
      end
    end
    local long, gap, d = r[3] == "tram" and 4 or 11, r[3] == "tram" and 6 or 9, 0
    while d + long <= total do
      local x0, y0 = point(d)
      local x1, y1 = point(d + long)
      dash(fr, x0, y0, x1, y1, ROUTE[r[3]] or ROUTE.boat)
      d = d + long + gap
    end
    local x, y = point(total / 2)
    sheet(fr, r[3], x, y, "OVERLAY", 1)
  end
end

function Board.New(parent, scale)
  local b = setmetatable({ tokens = {}, scale = scale or 1, clock = 0, look = 0 }, Board)
  local frame = CreateFrame("Frame", nil, parent)
  frame:SetSize(D.W * b.scale, D.H * b.scale)
  if frame.SetClipsChildren then frame:SetClipsChildren(true) end
  K.Fill(frame, "night"):SetAllPoints()
  b.frame = frame
  local canvas = CreateFrame("Button", nil, frame)
  canvas:SetSize(D.W, D.H)
  canvas:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
  canvas:SetScale(b.scale)
  b.canvas = canvas
  local level = canvas:GetFrameLevel()
  if type(level) ~= "number" then level = 1 end
  local function layer(add)
    local fr = CreateFrame("Frame", nil, canvas)
    fr:SetAllPoints(canvas)
    fr:SetFrameLevel(level + add)
    return fr
  end
  Board.DrawMap(canvas)
  local ground = layer(1) -- borders, roads, cities and discs: under the figures
  b.ground = ground
  b.stage = Stage.New(canvas, D.W, D.H, level + 3)
  b.top = layer(6)        -- banners and numbers
  routes(ground)
  for _, r in ipairs(D.ROADS) do
    local a, z = D.ZONES[r[1]], D.ZONES[r[2]]
    local dx, dy = z.x - a.x, z.y - a.y
    local len = math.max(1, math.sqrt(dx * dx + dy * dy))
    for i = -2, 2 do
      sheet(ground, "dot", r[3] + dx / len * i * 6.5, r[4] + dy / len * i * 6.5, "OVERLAY", 0):SetVertexColor(1, 0.94, 0.75) -- fixed color: the road dots on the map
    end
  end
  for id, z in pairs(D.ZONES) do
    local e = { id = id, z = z }
    e.border = border(ground, z, 0)
    if z.city and z.mark then sheet(ground, "castle", z.mark[1], z.mark[2], "OVERLAY", 2) end
    e.stand = sheet(ground, "stand", z.x + SPOT_X, z.y + SPOT_Y, "OVERLAY", 3)
    e.disc = sheet(ground, "disc", z.x + SPOT_X, z.y + SPOT_Y, "OVERLAY", 4)
    e.pole = sheet(b.top, "banner", z.x, z.y, "ARTWORK", 1)
    e.cloth = sheet(b.top, "cloth", z.x, z.y, "ARTWORK", 2)
    e.number = K.Text(b.top, 20, "white", nil, "CENTER")
    e.number:SetPoint("CENTER", e.cloth, "CENTER", 0, 3)
    b.tokens[id] = e
  end
  -- where the war is fought on one continent, the other lies in the dark
  b.dark = {}
  for i = 1, 2 do
    local d = K.Fill(ground, "night", 0.72, "OVERLAY", 5)
    local mid = (part(2).left + part(2).fadeTo) / 2
    d:SetPoint("TOPLEFT", canvas, "TOPLEFT", i == 1 and 0 or mid, 0)
    d:SetPoint("BOTTOMRIGHT", canvas, "BOTTOMLEFT", i == 1 and mid or D.W, 0)
    d:Hide()
    b.dark[i] = d
  end
  canvas:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  canvas:SetScript("OnClick", function(_, button)
    local id = b:Under()
    if b.onClick then b.onClick(button == "RightButton" and "back" or id) end
  end)
  canvas:SetScript("OnLeave", function() b:Hover(nil) end)
  return b
end

-- The land under the mouse: its banner or figure first (they reach over borders), then
-- the land the game's own map names there.
function Board:Under()
  local c = self.canvas
  if not c:IsMouseOver() then return nil end
  local cx, cy = GetCursorPosition()
  local s, left, top = c:GetEffectiveScale(), c:GetLeft(), c:GetTop()
  if not (num(cx) and num(cy) and num(s) and s > 0 and num(left) and num(top)) then return nil end
  return self:At(cx / s - left, top - cy / s)
end
function Board:At(x, y)
  local best, near
  for id, e in pairs(self.tokens) do
    if e.on then
      local dx, dy = x - e.x, y - e.y
      local d = dx * dx + dy * dy
      if d < 24 * 24 and (not near or d < near) then best, near = id, d end
      if e.plate and e.plate.on then
        dy = dy - PLATE_Y
        d = dx * dx + dy * dy
        if math.abs(dx) < PLATE_W / 2 and math.abs(dy) < PLATE_H / 2 and (not near or d < near) then best, near = id, d end
      end
      if e.kind then
        dx, dy = x - (e.z.x + SPOT_X), y - (e.z.y + SPOT_Y - 20)
        d = dx * dx + dy * dy
        if math.abs(dx) < 20 and math.abs(dy) < 24 and (not near or d < near) then best, near = id, d end
      end
    end
  end
  if best then return best end
  local M = _G.C_Map
  if not (M and M.GetMapInfoAtPosition) then return nil end
  local map, nx, ny = Board.ToMap(x, y)
  local ok, info = pcall(M.GetMapInfoAtPosition, map, nx, ny)
  local id = ok and type(info) == "table" and info.mapID
  return id and self.tokens[id] and self.tokens[id].on and id or nil
end

function Board:Hover(id)
  if id == self.over then return end
  local was = self.over
  self.over = id -- (first: Glow asks which land is pointed at)
  if was then self:Glow(was) end
  if id then self:Glow(id) end
  if self.onHover then self.onHover(id) end
end

local HALO = { { -1.6, 0 }, { 1.6, 0 }, { 0, 1.6 }, { 0, -1.6 } }
-- A land's bright border: pointed at, picked, or somewhere the picked army can go.
function Board:Glow(id)
  local e = self.tokens[id]
  local kind = id == self.from and "from" or id == self.to and "to" or self.targets and self.targets[id] or id == self.over and "over" or nil
  if kind == "to" and self.targets and self.targets[id] == "march" then kind = "march" end
  local aim = kind == "attack" or kind == "to"
  if e.halo then for _, t in ipairs(e.halo) do t:SetShown(aim) end end
  if not kind then if e.glow then e.glow:Hide(); e.pulse = nil end return end
  if aim and not e.halo then
    -- a light border alone is lost on the yellow map: a broad red one lies under it
    e.halo = {}
    for i, at in ipairs(HALO) do
      local t = border(self.ground, e.z, 2)
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", self.ground, "TOPLEFT", e.z.border[6] + at[1], -e.z.border[7] + at[2])
      t:SetVertexColor(0.92, 0.05, 0.02) -- fixed color: the red of lands that can be attacked, on the map
      e.halo[i] = t
    end
  end
  if not e.glow then
    e.glow = border(self.ground, e.z, 3)
    e.glow:SetBlendMode("ADD")
  end
  local r, g, bl = 1, 0.93, 0.70 -- fixed color: marks on the map: white gold picked, red to attack, green to march
  if aim then r, g, bl = 1, 0.32, 0.18 elseif kind == "march" then r, g, bl = 0.45, 1, 0.45 end
  e.glow:SetVertexColor(r, g, bl)
  e.glow:SetAlpha(1)
  e.glow:Show()
  e.pulse = kind == "attack" or kind == "march" or nil
end

function Board:Mark(from, targets, to)
  self.from, self.targets, self.to = from, targets, to
  for id in pairs(self.tokens) do self:Glow(id) end
  self:Arrow(from, to)
end

-- The chance to take a land, on a small plate under its banner: green is good, gold is
-- a gamble, red is bad.
function Board:Chances(list)
  for id, e in pairs(self.tokens) do
    local p, n = e.plate, list and e.on and list[id]
    if n and not p then
      p = { rim = K.Fill(self.top, "dark", 1, "OVERLAY", 1), fill = K.Fill(self.top, "dark", 1, "OVERLAY", 2), text = K.Text(self.top, 14, "white", nil, "CENTER") }
      p.rim:SetSize(PLATE_W, PLATE_H); p.fill:SetSize(PLATE_W - 4, PLATE_H - 4)
      p.fill:SetPoint("CENTER", p.rim); p.text:SetPoint("CENTER", p.rim, 0, 0)
      p.text:SetDrawLayer("OVERLAY", 3)
      e.plate = p
    end
    if p then
      p.on = n and true or nil
      for _, k in ipairs({ "rim", "fill", "text" }) do p[k]:SetShown(p.on == true) end
      if n then
        p.rim:ClearAllPoints()
        p.rim:SetPoint("CENTER", self.top, "TOPLEFT", e.x, -(e.y + PLATE_Y))
        p.fill:SetColorTexture(Board.Odds(n))
        p.text:SetText(n .. "%")
      end
    end
  end
end
function Board.Odds(percent)
  if percent >= 75 then return 0.17, 0.50, 0.15, 1 elseif percent >= 50 then return 0.70, 0.47, 0.06, 1 end -- fixed color: the plates of the odds
  return 0.66, 0.13, 0.09, 1
end

-- A thick line along the road from one land to the other
function Board:Arrow(from, to)
  self.lines = self.lines or {}
  local n = 0
  if from and to then
    local lands = self.view and self.view.pos[to] and self.view.pos[to].owner == (self.view.pos[from] or {}).owner and Board.Route(self.view.pos, from, to) or { from, to }
    local p = Board.Path(lands)
    for i = 2, #p do
      for k = 1, 2 do
        n = n + 1
        local l = self.lines[n]
        if not l then
          l = line(self.ground, 0, 0, 1, 1, k == 1 and 10 or 5, k == 1 and 5 or 6)
          if not l then return end
          if k == 1 then l:SetColorTexture(0.10, 0.03, 0.01, 0.8) else l:SetColorTexture(1, 0.80, 0.30, 1) end -- fixed color: the war arrow on the map
          l:SetDrawLayer("OVERLAY", k == 1 and 5 or 6)
          self.lines[n] = l
        end
        l:SetStartPoint("TOPLEFT", self.ground, p[i - 1][1], -p[i - 1][2])
        l:SetEndPoint("TOPLEFT", self.ground, p[i][1], -p[i][2])
        l:Show()
      end
    end
  end
  for i = n + 1, #self.lines do self.lines[i]:Hide() end
end

-- The state of the war. Only what changed is touched.
function Board:Show(view, races)
  self.view = view
  local maps = {}
  for id, e in pairs(self.tokens) do
    local cell = view and view.pos[id]
    local on = cell ~= nil
    if on then maps[e.z.map] = true end
    local owner, armies = on and cell.owner or -1, on and cell.armies or 0
    local race = owner > 0 and races[owner] or nil
    if e.owner ~= owner or e.race ~= race or e.armies ~= armies or e.on ~= on then
      e.on, e.owner, e.race, e.armies = on, owner, race, armies
      local c = race and Board.COLOR[race] or Board.WILD
      if race then
        e.border:SetVertexColor(math.min(1, c[1] * 1.16 + 0.1), math.min(1, c[2] * 1.16 + 0.1), math.min(1, c[3] * 1.16 + 0.1), 1)
      else
        e.border:SetVertexColor(0.17, 0.11, 0.06, 0.6) -- fixed color: brown ink around a land nobody holds
      end
      -- (a taken land stands empty for a moment, until the winner moves in)
      e.kind = race and armies > 0 and not e.z.tight and Board.Kind(armies) or nil
      e.x, e.y = e.z.x, e.z.y
      if e.kind then e.x, e.y = e.x + BANNER_X[e.kind], e.y + BANNER_Y end
      for _, t in ipairs({ e.pole, e.cloth }) do
        t:ClearAllPoints()
        t:SetPoint("CENTER", self.top, "TOPLEFT", e.x, -e.y)
        t:SetShown(on)
      end
      e.cloth:SetVertexColor(c[1], c[2], c[3])
      e.number:SetText(on and tostring(armies) or "")
      e.number:SetFont(select(1, e.number:GetFont()), armies > 99 and 15 or 20, "OUTLINE")
      e.stand:SetShown(e.kind ~= nil); e.disc:SetShown(e.kind ~= nil)
      e.disc:SetVertexColor(c[1], c[2], c[3])
      if e.kind then
        self.stage:Put(id, { race = race, kind = e.kind, x = e.z.x + SPOT_X, y = e.z.y + SPOT_Y })
      else
        self.stage:Drop(id)
      end
    end
  end
  self.dark[1]:SetShown(view ~= nil and not maps[D.PARTS[1].map])
  self.dark[2]:SetShown(view ~= nil and not maps[D.PARTS[2].map])
end

-- Soldiers walk from land to land over the real road. done runs when the first arrives.
function Board:March(from, to, race, seconds, done)
  local lands = self.view and Board.Route(self.view.pos, from, to) or { from, to }
  local path = Board.Path(lands)
  self:Halt()
  self.marching = true
  for i = 1, 3 do
    local shifted = {}
    for k, p in ipairs(path) do shifted[k] = { p[1] + (i - 2) * 9, p[2] + (i == 2 and 5 or 0) } end
    self.stage:Put("walk" .. i, { race = race, kind = "soldier", x = shifted[1][1], y = shifted[1][2], size = 0.8 })
    self.stage:Walk("walk" .. i, shifted, seconds, i == 1 and function() self:Halt(); if done then done() end end or nil)
  end
end
function Board:Halt()
  if not self.marching then return end
  self.marching = nil
  for i = 1, 3 do self.stage:Drop("walk" .. i) end
end

function Board:Tick(dt)
  self.clock = self.clock + dt
  self.stage:Tick(dt)
  local a = 0.62 + 0.38 * math.sin(self.clock * 4)
  for id in pairs(self.targets or {}) do
    local e = self.tokens[id]
    if e and e.pulse and e.glow then e.glow:SetAlpha(id == self.over and 1 or a) end
  end
  self.look = self.look - dt
  if self.look <= 0 then
    self.look = 0.05
    self:Hover(self:Under())
  end
end

function Board:Rescaled() self.stage:Moved() end
