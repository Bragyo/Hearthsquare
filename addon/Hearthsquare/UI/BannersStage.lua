-- The living figures of Banners over Azeroth: the game's own soldiers, riders and war
-- machines standing on a flat picture. One stage is one 3D view laid over a frame; a
-- figure is put on it by the place it should stand on that frame, in the frame's own
-- units. Used by the war map, the battle card, the army cards and the Game Hall.
--
--   local st = HSQ.BannersStage.New(parent, w, h, level)
--   st:Put(key, { race, kind = "soldier"|"rider"|"machine", x, y, size = 1, flip })
--   st:Walk(key, { {x, y}, ... }, seconds, onDone)      along these points, turned that way
--   st:Act(key, "attack"|"hit"|"cheer"|"fall")           one movement, then back to its pose
--   st:Drop(key), st:Clear(), st:Tick(dt) (from the owner's OnUpdate)
--
-- Learned in the game (docs/GAMES-PLAN.md): the game multiplies a figure's place by its
-- size; Project3DPointTo2D says where a point lands but not in what units, so it is
-- worked out and checked; models are set out of sight and brought in once loaded.
-- Every call into the game goes through pcall: without the 3D view there are no figures
-- and everything else goes on.
local _, HSQ = ...
local Stage = {}
Stage.__index = Stage
HSQ.BannersStage = Stage
local Data = HSQ.BannersData

local FOV, PITCH, DIST = 0.3, 0.28, 240 -- far away, a narrow view, looking down about 16 degrees
local NEAR = 0.3   -- whoever stands lower on the picture stands nearer: in front of the others
local FAR = 20000  -- where a figure waits while it loads: behind the camera
local STAND, WALK, MOUNT = 0, 4, 91
local WALK_YARDS = 2.5 -- yards a second of the walking animation at full size
local PART = { soldier = "foot", rider = "ride", machine = "siege" }
-- one movement by the pose a soldier stands in: 26 one hand, 27 two hands, 29 bow
local ACT = {
  attack = { [26] = 17, [27] = 18, [29] = 46 }, hit = { [26] = 9, [27] = 9, [29] = 9 },
  cheer = { [26] = 68, [27] = 68, [29] = 68 }, fall = { [26] = 1, [27] = 1, [29] = 1 },
}

local function num(v) return type(v) == "number" and not HSQ.Util.IsSecret(v) and v == v and v > -1e9 and v < 1e9 end

-- obj:method(...) without ever raising
local function call(obj, method, ...)
  local fn = obj and obj[method]
  if type(fn) ~= "function" then return false end
  local ok, a, b, c, d, e, f = pcall(fn, obj, ...)
  if not ok then return false end
  return true, a, b, c, d, e, f
end

---------------------------------------------------------------------------
-- Where a point of the picture lies in the 3D view (no game needed; tested offline)
---------------------------------------------------------------------------
-- four pairs { u, v, x, y }; answers h with x = (h1 u + h2 v + h3) / w, y = (h4 u + h5 v + h6) / w, w = h7 u + h8 v + 1
function Stage.Solve(four)
  local A = {}
  for _, p in ipairs(four) do
    local u, v, x, y = p[1], p[2], p[3], p[4]
    A[#A + 1] = { u, v, 1, 0, 0, 0, -u * x, -v * x, x }
    A[#A + 1] = { 0, 0, 0, u, v, 1, -u * y, -v * y, y }
  end
  if #A ~= 8 then return nil end
  for c = 1, 8 do
    local best = c
    for r = c + 1, 8 do if math.abs(A[r][c]) > math.abs(A[best][c]) then best = r end end
    if math.abs(A[best][c]) < 1e-12 then return nil end
    A[c], A[best] = A[best], A[c]
    for r = 1, 8 do
      if r ~= c then
        local k = A[r][c] / A[c][c]
        if k ~= 0 then for j = c, 9 do A[r][j] = A[r][j] - k * A[c][j] end end
      end
    end
  end
  local h = {}
  for i = 1, 8 do h[i] = A[i][9] / A[i][i] end
  return h
end

function Stage.Map(h, u, v)
  local w = h[7] * u + h[8] * v + 1
  if math.abs(w) < 1e-12 then return nil end
  return (h[1] * u + h[2] * v + h[3]) / w, (h[4] * u + h[5] * v + h[6]) / w
end

---------------------------------------------------------------------------
-- Actors
---------------------------------------------------------------------------
-- The game multiplies the place by the figure's own size: it is handed over divided by it.
local function put(a, s, x, y, z, yaw)
  call(a, "SetScale", s)
  call(a, "SetPosition", x / s, y / s, z / s)
  if yaw then call(a, "SetYaw", yaw) end
end
local function park(a)
  if not a then return end
  put(a, 1, FAR, 0, 0)
  call(a, "Hide")
end
local function setModel(a, m)
  call(a, "Show")
  call(a, "SetAlpha", 1)
  put(a, 1, FAR, 0, 0, 0)
  if m.display then return call(a, "SetModelByCreatureDisplayID", m.display, false) end
  return call(a, "SetModelByFileID", m.file)
end
local function loaded(a)
  local ok, v = call(a, "IsLoaded")
  return ok and v == true
end

function Stage:Actor()
  local free = table.remove(self.free)
  if free then return free end
  local ok, a = call(self.scene, "CreateActor")
  if not ok or not a then ok, a = call(self.scene, "CreateActor", nil, "ModelSceneActorTemplate") end
  return ok and a or nil
end
function Stage:Return(a)
  if not a then return end
  park(a)
  self.free[#self.free + 1] = a
end

-- What a figure is made of: its main model, and a rider or a second model on top.
local function spec(kind, race)
  local U = Data.UNITS[race] or Data.UNITS.human
  local fit = U[PART[kind] or "foot"]
  local soldier = { display = U.soldier }
  if kind == "rider" then return { body = { display = U.mount }, second = soldier, weapons = U.weapons, fit = fit } end
  if kind == "machine" then
    local m = U.machine
    return { body = m, second = m.on and { file = m.on } or nil, fit = fit }
  end
  return { body = soldier, weapons = U.weapons, fit = fit, pose = fit.pose }
end

---------------------------------------------------------------------------
-- A stage
---------------------------------------------------------------------------
function Stage.New(parent, w, h, level)
  local s = setmetatable({ w = w, h = h, figures = {}, free = {}, tries = 0, wait = 0, check = 0, clock = 0 }, Stage)
  local ok, scene = pcall(CreateFrame, "ModelScene", nil, parent)
  if not ok or not scene then return s end
  scene:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  scene:SetSize(w, h)
  if level then call(scene, "SetFrameLevel", level) end
  call(scene, "EnableMouse", false)
  local kind = _G.Enum and _G.Enum.ModelLightType and _G.Enum.ModelLightType.Directional or 0
  call(scene, "SetLightType", kind)
  call(scene, "SetLightVisible", true)
  call(scene, "SetLightDirection", -0.72, 0.35, -0.60) -- from in front and above
  call(scene, "SetLightAmbientColor", 0.60, 0.57, 0.53)
  call(scene, "SetLightDiffuseColor", 0.72, 0.67, 0.58)
  call(scene, "SetCameraFieldOfView", FOV)
  call(scene, "SetCameraNearClip", 1)
  call(scene, "SetCameraFarClip", 2000)
  call(scene, "SetCameraPosition", DIST * math.cos(PITCH), 0, DIST * math.sin(PITCH))
  call(scene, "SetCameraOrientationByYawPitchRoll", math.pi, PITCH, 0)
  s.scene = scene
  return s
end

-- The frame it lies on has another size now.
function Stage:Resize(w, h)
  if w == self.w and h == self.h then return end
  self.w, self.h = w, h
  if self.scene then self.scene:SetSize(w, h) end
  self:Moved()
end

-- Asks for the weapons early, so the game has them when they are tried on.
function Stage.Warm()
  local I = _G.C_Item
  if Stage.warm or not (I and I.RequestLoadItemDataByID) then return end
  Stage.warm = true
  for _, u in pairs(Data.UNITS) do
    for _, id in ipairs(u.weapons or {}) do pcall(I.RequestLoadItemDataByID, id) end
  end
end

-- The middle of the view must land in the middle of the frame: of the units the answer
-- may be in, the one that puts it closest wins.
function Stage:Calibrate()
  local s = self.scene
  if not s then return false end
  self.tries = self.tries + 1
  local function proj(x, y, z)
    local ok, px, py = call(s, "Project3DPointTo2D", x, y, z)
    if ok and num(px) and num(py) then return px, py end
  end
  local cx, cy = proj(0, 0, 0)
  local nx, ny = proj(-12 * math.sin(PITCH), 0, 12 * math.cos(PITCH)) -- straight up on the screen
  if not (cx and nx) then return false end
  local ok, eff = call(s, "GetEffectiveScale")
  if not (ok and num(eff) and eff > 0) then eff = 1 end
  local okL, left = call(s, "GetLeft")
  local okB, bottom = call(s, "GetBottom")
  left, bottom = okL and num(left) and left or 0, okB and num(bottom) and bottom or 0
  local best
  for _, r in ipairs({ { eff, 0, 0 }, { 1, 0, 0 }, { eff, left, bottom } }) do
    local off = math.abs(cx / r[1] - r[2] - self.w / 2) + math.abs(cy / r[1] - r[3] - self.h / 2)
    if not best or off < best.off then best = { off = off, k = r[1], x = r[2], y = r[3] } end
  end
  if best.off > self.w * 0.15 then return false end
  local up = ny > cy -- the answer counts upward
  local function conv(px, py)
    local u, v = px / best.k - best.x, py / best.k - best.y
    return u, up and self.h - v or v
  end
  local four = {}
  -- (a flat hall picture is far wider than high: the four points stay inside a small square)
  for _, g in ipairs({ { 8, 8 }, { 8, -8 }, { -8, 8 }, { -8, -8 } }) do
    local px, py = proj(-g[2] * math.sin(PITCH), g[1], g[2] * math.cos(PITCH))
    if not px then return false end
    local u, v = conv(px, py)
    four[#four + 1] = { u / 1000, v / 1000, g[1], g[2] }
  end
  local h = Stage.Solve(four)
  if not h then return false end
  self.map, self.conv, self.proj = h, conv, proj
  return true
end

-- Where a point of the frame lies in the view, on a wall that faces the camera, moved
-- along its line of sight so that lower points are nearer.
function Stage:Spot(px, py)
  local right, up = Stage.Map(self.map, px / 1000, py / 1000)
  if not right then return nil end
  local cp, sp = math.cos(PITCH), math.sin(PITCH)
  local cx, cz = DIST * cp, DIST * sp
  local t = 1 - NEAR * (py / self.h - 0.5)
  return cx + (-up * sp - cx) * t, right * t, cz + (up * cp - cz) * t
end

-- The place, and how large a model must be there for one of its yards to be `u` units of the frame
function Stage:Place(px, py, u)
  local x, y, z = self:Spot(px, py)
  if not x then return nil end
  local a1, b1 = self.proj(x, y - 0.5, z)
  local a2, b2 = self.proj(x, y + 0.5, z)
  if not (a1 and a2) then return nil end
  local u1, v1 = self.conv(a1, b1)
  local u2, v2 = self.conv(a2, b2)
  local per = math.sqrt((u2 - u1) ^ 2 + (v2 - v1) ^ 2)
  if per <= 0 then return nil end
  return u / per, x, y, z
end

local function seat(f, s, x, y, z, yaw)
  put(f.main, s, x, y, z, yaw)
  local on = f.spec.second and f.extra and f.spec.fit.seat
  if on then
    local c, sn = math.cos(yaw), math.sin(yaw)
    put(f.extra, s * on[4], x + (on[1] * c - on[2] * sn) * s, y + (on[1] * sn + on[2] * c) * s, z + on[3] * s, yaw)
  end
end

function Stage:Seat(f)
  if f.state ~= "ready" or not self.map or f.path then return end
  local fit, size = f.spec.fit, f.size
  local s, x, y, z = self:Place(f.x - (f.flip and -1 or 1) * fit.mid * size, f.y, fit.u * size)
  if s then seat(f, s, x, y, z, f.flip and -fit.yaw or fit.yaw) end
end

local function pose(f, anim, rate, offset)
  if f.anim == anim then return end
  f.anim = anim
  call(f.main, "SetAnimation", anim, 0, rate or 1, offset or 0)
end

function Stage:Finish(f)
  local off = (f.i % 7) * 0.37 -- so they do not all breathe together
  local armed = f.spec.weapons and (f.spec.second and f.extra or f.main)
  if armed then
    for _, id in ipairs(f.spec.weapons) do call(armed, "TryOn", "item:" .. id) end
    call(armed, "SetSheathed", false, false)
  end
  if f.spec.second and f.extra and f.spec.weapons then call(f.extra, "SetAnimation", MOUNT, 0, 1, off) end
  f.state, f.anim = "ready", nil
  self:Seat(f)
  pose(f, f.spec.pose or STAND, 1, off)
  if f.alpha then self:Alpha(f, f.alpha) end
end

function Stage:Alpha(f, a)
  f.alpha = a
  call(f.main, "SetAlpha", a)
  if f.extra then call(f.extra, "SetAlpha", a) end
end

-- Puts a figure where it should stand, or moves the one with this key there.
function Stage:Put(key, d)
  local f = self.figures[key]
  local sig = d.kind .. ":" .. d.race
  if f and f.sig ~= sig then self:Drop(key); f = nil end
  if not f then
    self.count = (self.count or 0) + 1
    f = { key = key, sig = sig, i = self.count, spec = spec(d.kind, d.race), state = "off" }
    self.figures[key] = f
  end
  f.race, f.kind = d.race, d.kind
  f.x, f.y, f.size, f.flip, f.path = d.x, d.y, d.size or 1, d.flip and true or false, nil
  if not self.scene then return f end
  if f.state == "off" then
    f.main = self:Actor()
    if not f.main then f.state = "failed"; return f end
    f.state, f.since = "loading", self.clock
    setModel(f.main, f.spec.body)
    if f.spec.second then
      f.extra = self:Actor()
      if f.extra then setModel(f.extra, f.spec.second) end
    end
  else
    self:Seat(f)
  end
  return f
end

function Stage:Drop(key)
  local f = self.figures[key]
  if not f then return end
  self.figures[key] = nil
  self:Return(f.main); self:Return(f.extra)
end
function Stage:Clear() for key in pairs(self.figures) do self:Drop(key) end end

-- One movement, then back to the pose. Riders and machines only have the horse's or nothing.
function Stage:Act(key, what)
  local f = self.figures[key]
  local list = ACT[what]
  if not f or f.state ~= "ready" or not list then return end
  local who = f.spec.second and f.spec.weapons and f.extra or f.main
  local pose1 = f.spec.pose or f.kind == "rider" and 26 or nil
  if not pose1 then return end
  if f.kind == "rider" and what == "fall" then return end
  local anim = list[pose1] or list[26]
  if f.kind == "rider" then return end -- (a rider keeps the saddle: no movement of its own fits)
  f.anim = anim
  call(who, "SetAnimation", anim, 0, 1, 0)
  f.back = what ~= "fall" and self.clock + 1.1 or nil
end

-- points: { { x, y }, ... }; it walks them in `seconds`, looking where it goes
function Stage:Walk(key, points, seconds, onDone)
  local f = self.figures[key]
  if not f then if onDone then onDone() end return end
  local total, at = 0, { 0 }
  for i = 2, #points do
    total = total + math.sqrt((points[i][1] - points[i - 1][1]) ^ 2 + (points[i][2] - points[i - 1][2]) ^ 2)
    at[i] = total
  end
  f.path = { points = points, at = at, total = math.max(1, total), t = 0, seconds = math.max(0.05, seconds), done = onDone }
end

function Stage:Step(f, dt)
  local p = f.path
  p.t = p.t + dt
  local d = math.min(1, p.t / p.seconds) * p.total
  local i = 2
  while i < #p.points and d > p.at[i] do i = i + 1 end
  local a, b = p.points[i - 1], p.points[i]
  local k = p.at[i] > p.at[i - 1] and math.min(1, (d - p.at[i - 1]) / (p.at[i] - p.at[i - 1])) or 1
  local dx, dy = b[1] - a[1], b[2] - a[2]
  f.x, f.y = a[1] + dx * k, a[2] + dy * k
  if f.state == "ready" and self.map then
    local u = f.spec.fit.u * f.size
    local s, x, y, z = self:Place(f.x, f.y, u)
    if s then seat(f, s, x, y, z, math.atan2(dx, dy)) end
    if f.anim ~= WALK then pose(f, WALK, math.max(0.7, math.min(2.2, p.total / p.seconds / (WALK_YARDS * u)))) end
  end
  if p.t >= p.seconds then
    f.path = nil
    if f.state == "ready" then pose(f, f.spec.pose or STAND) end
    if p.done then p.done() end
  end
end

-- The stage was scaled or moved: work out again where its points land.
function Stage:Moved() self.again = self.clock + 0.3 end

function Stage:Tick(dt)
  self.clock = self.clock + dt
  if not self.scene then
    for _, f in pairs(self.figures) do if f.path then self:Step(f, dt) end end
    return
  end
  if self.again and self.clock >= self.again then self.again, self.map, self.tries = nil, nil, 0 end
  if not self.map and self.tries < 40 then
    self.wait = self.wait - dt
    if self.wait <= 0 then
      self.wait = 0.2
      if self:Calibrate() then for _, f in pairs(self.figures) do self:Seat(f) end end
    end
  end
  self.check = self.check - dt
  local look = self.check <= 0
  if look then self.check = 0.1 end
  for _, f in pairs(self.figures) do
    if look and f.state == "loading" and self.map then
      if loaded(f.main) and (not f.extra or loaded(f.extra)) then self:Finish(f)
      elseif not f.shown and self.clock - f.since > 2.5 then
        -- perhaps the game only loads what the camera sees
        f.shown = true
        local s, x, y, z = self:Place(f.x, f.y, f.spec.fit.u * f.size)
        if s then put(f.main, s, x, y, z); if f.extra then put(f.extra, s, x, y, z) end end
      elseif self.clock - f.since > 12 then f.state = "failed" end
    end
    if f.back and self.clock >= f.back then f.back = nil; pose(f, f.spec.pose or STAND) end
  end
  -- (a walk that ends may put or drop figures: it runs over a list of its own)
  local walking
  for _, f in pairs(self.figures) do if f.path then walking = walking or {}; walking[#walking + 1] = f end end
  for _, f in ipairs(walking or {}) do if self.figures[f.key] == f and f.path then self:Step(f, dt) end end
end
