-- RollFx: the roll animations of the dice games (both Deathroll screens).
-- Built from the game's own art and sounds (the winner's banner uses the add-on's
-- own crimson plate); no frames of its own besides
-- the small ones each effect needs. Nothing here knows about tables, seats or
-- the Game Hall window, so any screen can use it.
--
--   RollFx.On()                 true unless "Game animations" is switched off
--   RollFx.Set(on)              switch it (kept in HSQ.DB.char.games.fx)
--   RollFx.Number(fs, format)   a counter on a font string:
--       :Spin(to, from, onDone)   count from `from` (or the shown number) to `to`, down
--                                 or up (Party Deathroll: back to the start after a 1),
--                                 in about a second, slowing, then land with a bounce.
--                                 onDone runs once, when it lands. A new Spin or Set
--                                 replaces a running spin (its onDone is dropped).
--       :Set(n)                   show n at once, stop a running spin
--       :Busy()                   the number a running spin is heading for, or nil
--       :Finish()                 land a running spin now (onDone runs)
--       format(n) -> text         optional; default "1,000"
--   RollFx.Dice(parent, size)   a frame with two dice: :Roll(seconds) tumbles them,
--                               :Rest() stops; they rest by themselves after `seconds`.
--   RollFx.FallBar(parent, width)  a thin bar: :Set(value, start, animate): full at
--                               the start, shrinking on a log scale, gold, red near
--                               the bottom. :Resize(width), :Busy(), :Finish().
--                               .frac holds the shown part (0 to 1).
--   RollFx.Shake(frame)         a short shake.
--   RollFx.Flash(frame, r, g, b)  a colour wash over the frame that fades.
--   RollFx.Skull(frame, still)  a skull mark on a plate or row; pops in unless `still`
--   RollFx.Crown(frame, still)  the same with a crown. Both return the mark:
--       :Hide(), :Place(point, x, y), .shown, .frame
--   RollFx.ClearMarks(frame)    hide the skull and the crown of a frame
--   RollFx.MarkOf(frame, kind)  the "skull" or "crown" mark of a frame, or nil
--   RollFx.Fraction(value, start)  the fall bar's part (log scale), 0 to 1
--   RollFx.Winner(parent, name, sub, inside)  the winner's banner: the add-on's own
--                               crimson plate (the red buttons' art) with a crown, the
--                               name in the title font, `sub` under it, gold coins and a
--                               fanfare. It fills `inside` (the number panel) so nothing
--                               beside it is covered; without `inside` it sits in the
--                               middle of parent. :Dismiss(); goes by itself after about
--                               six seconds or on a click. .shown, .frame, .inside. One
--                               per parent: a new call replaces the old banner.
--   RollFx.Banner(parent)       the banner over parent, if one was ever made
--   RollFx.Sound(kind)          "roll", "land", "out", "win", and for the board games
--                               "move", "capture", "check"; follows the sound setting
--   RollFx.Slide(frame, dx, dy, seconds, onDone)  a board piece on its way: the frame
--                               stands on the square it leaves and glides by (dx, dy).
--                               onDone runs once, when it lands (at once when nothing
--                               may move). A new Slide on the frame lands the old one first.
--   RollFx.Land(frame)          land a running slide of the frame now
--   RollFx.FadeOut(frame, seconds)  the frame is shown and fades away, then hides
--                               (hidden at once when nothing may move)
--
-- With the switch off, in combat, or when the frame is not on screen, every call
-- lands on its end state at once and plays no sound. Every effect stops when its
-- frame is hidden. Tests read the state fields (value, frac, shown, tumbling).
local _, HSQ = ...
local RollFx = {}
HSQ.RollFx = RollFx

RollFx.SPIN_TIME = 1.0   -- seconds a number spins
RollFx.BAR_TIME = 0.6    -- seconds the fall bar slides
RollFx.BANNER_TIME = 6   -- seconds the winner banner stays
RollFx.SLIDE_TIME = 0.22 -- seconds a board piece takes to its square
RollFx.RED_AT = 0.25     -- the fall bar turns red below this part of the start

-- The game's own art (each checked on WoW: Forever with the wow tools).
local DICE = { "Interface\\Icons\\INV_Misc_Dice_01", "Interface\\Icons\\INV_Misc_Dice_02" }
local SKULL = "Interface\\TargetingFrame\\UI-TargetingFrame-Skull"
local CROWN = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local COIN = "coin-gold-20x20" -- atlas
-- The game's sound kits: SOUNDKIT name, with its number for a client without the table.
local SOUNDS = {
  roll = { "UI_BONUS_LOOT_ROLL_START", 31579 },
  land = { "UI_BONUS_LOOT_ROLL_END", 31581 },
  out = { "UI_NEED_ROLL_NEGATIVE", 229321 },
  win = { "UI_RAID_BOSS_DEFEATED", 50111 },
  -- the board games: a piece set down, a ring of metal for a capture, a horn for check
  move = { "IG_ABILITY_ICON_DROP", 838 },
  capture = { "PUT_DOWN_SMALL_CHAIN", 1212 },
  check = { "PVP_THROUGH_QUEUE", 8459 },
}

---------------------------------------------------------------------------
-- The switch
---------------------------------------------------------------------------
local function store()
  local db = HSQ.DB
  local char = db and db.char
  if type(char) ~= "table" then return nil end
  if type(char.games) ~= "table" then char.games = {} end
  return char.games
end

local running = setmetatable({}, { __mode = "k" }) -- effects in motion: [object] = true

function RollFx.On()
  local g = store()
  return not (g and g.fx == false)
end

function RollFx.Set(on)
  local g = store()
  if g then g.fx = on and true or false end
  if not on then
    local list = {}
    for o in pairs(running) do list[#list + 1] = o end
    for _, o in ipairs(list) do o:Finish() end
  end
end

local function inCombat()
  return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false
end

local function visible(region)
  if not region or not region.IsVisible then return true end
  return region:IsVisible() and true or false
end

-- May an effect move now (on, out of combat, on screen)?
local function live(region)
  return RollFx.On() and not inCombat() and visible(region)
end

function RollFx.Sound(kind)
  if not RollFx.On() or inCombat() then return false end
  if HSQ.Settings and HSQ.Settings:Get("townSound") == false then return false end
  local s = SOUNDS[kind]
  if not s or not _G.PlaySound then return false end
  local kit = type(_G.SOUNDKIT) == "table" and _G.SOUNDKIT[s[1]] or s[2]
  pcall(_G.PlaySound, kit)
  return true
end

local function role(name, alpha)
  if HSQ.Skin then return HSQ.Skin:Role(name, alpha) end
  return 1, 1, 1, alpha or 1
end

---------------------------------------------------------------------------
-- Small animation builders
---------------------------------------------------------------------------
local function anim(group, kind, order, duration, smoothing, delay)
  local a = group:CreateAnimation(kind)
  a:SetOrder(order or 1)
  a:SetDuration(duration)
  if smoothing then a:SetSmoothing(smoothing) end
  if delay then a:SetStartDelay(delay) end
  return a
end

local function scale(group, order, duration, from, to, smoothing)
  local a = anim(group, "Scale", order, duration, smoothing)
  a:SetScaleFrom(from, from)
  a:SetScaleTo(to, to)
  return a
end

local function alpha(group, order, duration, from, to, delay)
  local a = anim(group, "Alpha", order, duration, nil, delay)
  a:SetFromAlpha(from)
  a:SetToAlpha(to)
  return a
end

local function move(group, order, duration, x, y, smoothing, delay)
  local a = anim(group, "Translation", order, duration, smoothing, delay)
  a:SetOffset(x, y)
  return a
end

---------------------------------------------------------------------------
-- The spinning number
---------------------------------------------------------------------------
local function commas(n)
  n = math.floor(tonumber(n) or 0)
  local text = tostring(n):reverse():gsub("(%d%d%d)", "%1,"):reverse()
  if text:sub(1, 1) == "," then text = text:sub(2) end
  return text
end

function RollFx.Number(fs, format)
  local o = { fs = fs, format = format or commas }
  local driver = CreateFrame("Frame", nil, fs:GetParent())
  driver:SetSize(1, 1)
  driver:SetPoint("TOPLEFT")
  o.driver = driver
  local bounce = fs:CreateAnimationGroup()
  scale(bounce, 1, 0.08, 1, 1.22, "OUT")
  scale(bounce, 2, 0.16, 1.22, 1, "IN_OUT")
  o.bounce = bounce

  local function show(n)
    o.value = n
    fs:SetText(o.format(n))
  end

  function o:Stop()
    driver:SetScript("OnUpdate", nil)
    self.spinning, self.target, self.onDone = nil, nil, nil
    running[self] = nil
  end

  function o:Set(n)
    self:Stop()
    bounce:Stop()
    show(tonumber(n) or 0)
  end

  function o:Busy()
    return self.spinning and self.target or nil
  end

  local function land(withBounce)
    local done, to = o.onDone, o.target
    o:Stop()
    show(to)
    if withBounce then
      bounce:Stop()
      bounce:Play()
      RollFx.Sound("land")
    end
    if done then done() end
  end

  function o:Finish()
    if self.spinning then land(false) end
  end

  function o:Step(elapsed)
    if not self.spinning then return end
    self.t = self.t + (tonumber(elapsed) or 0)
    local p = self.t / RollFx.SPIN_TIME
    if p >= 1 then return land(true) end
    local eased = 1 - (1 - p) ^ 3 -- fast first, slowing to the end
    local v = math.floor(self.target + (self.from - self.target) * (1 - eased) + 0.5)
    if v ~= self.value then show(v) end
  end

  function o:Spin(to, from, onDone)
    to = tonumber(to) or 0
    from = tonumber(from) or self.value or to
    self:Stop()
    bounce:Stop()
    self.target, self.onDone = to, onDone
    if from == to or not live(fs) then
      self.spinning = true -- so land() reads the target
      return land(false)
    end
    self.from, self.t, self.spinning = from, 0, true
    running[self] = true
    show(from)
    RollFx.Sound("roll")
    driver:SetScript("OnUpdate", function(_, elapsed) o:Step(elapsed) end)
  end

  -- hidden (window closed, a fight): land at once
  driver:SetScript("OnHide", function() o:Finish() end)
  return o
end

---------------------------------------------------------------------------
-- Two dice
---------------------------------------------------------------------------
function RollFx.Dice(parent, size)
  size = tonumber(size) or 26
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size * 2 + 6, size + 12)
  f.dice, f.groups = {}, {}
  for i = 1, 2 do
    local t = f:CreateTexture(nil, "ARTWORK")
    t:SetTexture(DICE[i])
    t:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    t:SetSize(size, size)
    t:SetPoint("BOTTOMLEFT", (i - 1) * (size + 6), 0)
    local g = t:CreateAnimationGroup()
    g:SetLooping("REPEAT")
    local turn = anim(g, "Rotation", 1, 0.46 + 0.08 * i)
    turn:SetDegrees(i == 1 and -360 or 360)
    turn:SetOrigin("CENTER", 0, 0)
    move(g, 1, 0.22, 0, 10, "OUT")
    move(g, 1, 0.22, 0, -10, "IN", 0.22)
    f.dice[i], f.groups[i] = t, g
  end
  f.tumbling = false
  local token = 0

  function f:Rest()
    token = token + 1
    for _, g in ipairs(self.groups) do g:Stop() end
    self.tumbling = false
    running[self] = nil
  end
  f.Finish = f.Rest

  function f:Roll(seconds)
    self:Rest()
    if not live(self) then return end
    for _, g in ipairs(self.groups) do g:Play() end
    self.tumbling = true
    running[self] = true
    local mine = token
    if _G.C_Timer then
      _G.C_Timer.After(tonumber(seconds) or RollFx.SPIN_TIME, function()
        if token == mine then f:Rest() end
      end)
    end
  end

  f:SetScript("OnHide", function(self) self:Rest() end)
  return f
end

---------------------------------------------------------------------------
-- The fall bar
---------------------------------------------------------------------------
-- How much of the start is left, on a log scale: 1 at the start, 0 at 1.
function RollFx.Fraction(value, start)
  value, start = tonumber(value), tonumber(start)
  if not value or not start or start <= 1 or value <= 1 then return 0 end
  local f = math.log(value) / math.log(start)
  if f > 1 then return 1 end
  return f
end

function RollFx.FallBar(parent, width)
  local f = CreateFrame("Frame", nil, parent)
  f.full = tonumber(width) or 200
  f:SetSize(f.full, 5)
  f.track = f:CreateTexture(nil, "BACKGROUND")
  f.track:SetAllPoints()
  f.track:SetColorTexture(role("track"))
  f.fill = f:CreateTexture(nil, "ARTWORK")
  f.fill:SetPoint("TOPLEFT")
  f.fill:SetPoint("BOTTOMLEFT")
  f.frac, f.red = 1, false

  local function paint(frac)
    f.frac = frac
    local red = frac < RollFx.RED_AT
    if red ~= f.red or not f.painted then
      f.red, f.painted = red, true
      f.fill:SetColorTexture(role(red and "bad" or "fill", 1))
    end
    f.fill:SetShown(frac > 0.001)
    f.fill:SetWidth(math.max(1, f.full * frac))
  end
  paint(1)

  function f:Stop()
    self:SetScript("OnUpdate", nil)
    self.goal = nil
    running[self] = nil
  end

  function f:Busy() return self.goal end

  function f:Finish()
    if self.goal then
      local goal = self.goal
      self:Stop()
      paint(goal)
    end
  end

  function f:Resize(w)
    if type(w) ~= "number" or w < 10 then return end
    self.full = w
    self:SetWidth(w)
    paint(self.frac)
  end

  function f:Set(value, start, animate)
    local goal = RollFx.Fraction(value, start)
    self:Stop()
    if not animate or not live(self) or math.abs(goal - self.frac) < 0.001 then return paint(goal) end
    local from, t = self.frac, 0
    self.goal = goal
    running[self] = true
    self:SetScript("OnUpdate", function(_, elapsed)
      t = t + (tonumber(elapsed) or 0)
      local p = math.min(1, t / RollFx.BAR_TIME)
      local eased = 1 - (1 - p) ^ 2
      if p >= 1 then return f:Finish() end
      paint(from + (goal - from) * eased)
    end)
  end

  f:SetScript("OnHide", function(self) self:Finish() end)
  return f
end

---------------------------------------------------------------------------
-- Shake and flash
---------------------------------------------------------------------------
local shakes = setmetatable({}, { __mode = "k" })
local flashes = setmetatable({}, { __mode = "k" })

function RollFx.Shake(frame)
  local g = shakes[frame]
  if not g then
    g = frame:CreateAnimationGroup()
    local offsets = { 7, -13, 11, -8, 5, -2 } -- adds up to 0: it ends where it began
    for i, x in ipairs(offsets) do move(g, i, 0.045, x, 0) end
    shakes[frame] = g
  end
  g:Stop()
  if not live(frame) then return false end
  g:Play()
  return true
end

function RollFx.Flash(frame, r, g, b)
  local fl = flashes[frame]
  if not fl then
    local tex = frame:CreateTexture(nil, "OVERLAY", nil, 7)
    tex:SetAllPoints()
    tex:SetAlpha(0)
    local group = tex:CreateAnimationGroup()
    group:SetToFinalAlpha(true)
    alpha(group, 1, 0.06, 0, 0.55)
    alpha(group, 2, 0.6, 0.55, 0)
    fl = { tex = tex, group = group }
    flashes[frame] = fl
  end
  if not r then r, g, b = role("bad") end
  fl.tex:SetColorTexture(r, g, b, 1)
  fl.group:Stop()
  fl.tex:SetAlpha(0)
  if not live(frame) then return false end
  fl.group:Play()
  return true
end

---------------------------------------------------------------------------
-- Board pieces: a slide to the new square, and a taken piece fading out
---------------------------------------------------------------------------
local slides = setmetatable({}, { __mode = "k" })
local fades = setmetatable({}, { __mode = "k" })

function RollFx.Slide(frame, dx, dy, seconds, onDone)
  local s = slides[frame]
  if not s then
    s = { token = 0 }
    s.group = frame:CreateAnimationGroup()
    s.move = move(s.group, 1, RollFx.SLIDE_TIME, 0, 0, "OUT")
    function s:Finish()
      running[self] = nil
      self.token = self.token + 1
      self.group:Stop()
      local fn = self.onDone
      self.onDone = nil
      if fn then fn() end
    end
    s.group:SetScript("OnFinished", function() s:Finish() end)
    slides[frame] = s
  end
  if s.onDone then s:Finish() end -- a piece still on its way lands first
  s.onDone = onDone
  if not live(frame) then
    s:Finish()
    return false
  end
  seconds = seconds or RollFx.SLIDE_TIME
  s.move:SetOffset(dx, dy)
  s.move:SetDuration(seconds)
  running[s] = true
  s.group:Play()
  -- an animation that was cut off (its frame hidden) never says it finished: land anyway
  local mine = s.token
  if _G.C_Timer then
    _G.C_Timer.After(seconds + 0.15, function()
      if s.token == mine and s.onDone then s:Finish() end
    end)
  end
  return true
end

function RollFx.Land(frame)
  local s = slides[frame]
  if s and s.onDone then s:Finish() end
end

function RollFx.FadeOut(frame, seconds)
  local fd = fades[frame]
  if not fd then
    fd = {}
    fd.group = frame:CreateAnimationGroup()
    fd.group:SetToFinalAlpha(true)
    fd.alpha = alpha(fd.group, 1, 0.3, 1, 0)
    function fd:Finish()
      running[self] = nil
      self.group:Stop()
      frame:Hide()
    end
    fd.group:SetScript("OnFinished", function() fd:Finish() end)
    fades[frame] = fd
  end
  fd.group:Stop()
  if not live(frame) then
    frame:Hide()
    return false
  end
  seconds = seconds or 0.3
  frame:SetAlpha(1)
  frame:Show()
  fd.alpha:SetDuration(seconds)
  running[fd] = true
  fd.group:Play()
  if _G.C_Timer then
    _G.C_Timer.After(seconds + 0.15, function()
      if running[fd] then fd:Finish() end
    end)
  end
  return true
end

---------------------------------------------------------------------------
-- Skull and crown
---------------------------------------------------------------------------
local marks = { skull = setmetatable({}, { __mode = "k" }), crown = setmetatable({}, { __mode = "k" }) }

local function mark(kind, frame, texture, still)
  local m = marks[kind][frame]
  if not m then
    local holder = CreateFrame("Frame", nil, frame)
    holder:SetSize(24, 24)
    holder:SetPoint("RIGHT", frame, "RIGHT", -8, 0)
    local level = frame.GetFrameLevel and frame:GetFrameLevel()
    if type(level) == "number" then holder:SetFrameLevel(level + 5) end
    local tex = holder:CreateTexture(nil, "OVERLAY")
    tex:SetAllPoints()
    tex:SetTexture(texture)
    local pop = holder:CreateAnimationGroup()
    alpha(pop, 1, 0.1, 0, 1)
    scale(pop, 1, 0.16, 0.2, 1.35, "OUT")
    scale(pop, 2, 0.14, 1.35, 1, "IN_OUT")
    holder:Hide()
    m = { frame = holder, tex = tex, pop = pop, shown = false }
    function m:Hide()
      self.shown = false
      self.pop:Stop()
      self.frame:Hide()
    end
    function m:Place(point, x, y)
      self.frame:ClearAllPoints()
      self.frame:SetPoint(point or "RIGHT", frame, point or "RIGHT", x or 0, y or 0)
    end
    marks[kind][frame] = m
  end
  if m.shown then return m end -- already there: no second pop
  m.shown = true
  m.frame:Show()
  m.pop:Stop()
  if not still and live(frame) then m.pop:Play() end
  return m
end

function RollFx.Skull(frame, still) return mark("skull", frame, SKULL, still) end
function RollFx.Crown(frame, still) return mark("crown", frame, CROWN, still) end

-- The skull or crown of a frame, if one was ever made ("skull" or "crown").
function RollFx.MarkOf(frame, kind)
  return marks[kind] and marks[kind][frame] or nil
end

function RollFx.ClearMarks(frame)
  for _, kind in pairs(marks) do
    local m = kind[frame]
    if m then m:Hide() end
  end
end

---------------------------------------------------------------------------
-- The winner banner
---------------------------------------------------------------------------
local banners = setmetatable({}, { __mode = "k" })
local COINS = 14

-- The plate behind the banner: the add-on's own crimson plate (the art the
-- red buttons use), or a flat dark panel with a thin gold edge when the
-- painted look is off. Returns the ink for the words on it.
local function bannerPlate(f)
  local Skin = HSQ.Skin
  if Skin and Skin:Enabled() and Skin:Path("plate-crimson") then
    Skin:Plate(f, "plate-crimson", "BACKGROUND")
    local ink = Skin:PlateInk("crimson")
    return ink[1], ink[2], ink[3]
  end
  local back = f:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  back:SetColorTexture(role("panel"))
  for _, edge in ipairs({ "TOP", "BOTTOM" }) do
    local line = f:CreateTexture(nil, "BORDER")
    line:SetHeight(1)
    line:SetPoint(edge .. "LEFT"); line:SetPoint(edge .. "RIGHT")
    line:SetColorTexture(role("trimLine"))
  end
  return role("bannerTitle")
end

local function buildBanner(parent)
  local b = { shown = false, token = 0 }
  local f = CreateFrame("Frame", nil, parent)
  b.frame = f
  f:EnableMouse(true)
  f:SetSize(344, 150)

  local inkR, inkG, inkB = bannerPlate(f)

  local crown = f:CreateTexture(nil, "OVERLAY")
  crown:SetTexture(CROWN)
  crown:SetSize(30, 30)
  crown:SetPoint("TOP", 0, -16)

  b.name = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  local face = HSQ.Skin and HSQ.Skin:TitleFont()
  if type(face) == "string" then b.name:SetFont(face, 28, "") end
  b.name:SetPoint("TOP", crown, "BOTTOM", 0, -2)
  b.name:SetWordWrap(false)
  b.name:SetTextColor(inkR, inkG, inkB)
  b.name:SetShadowOffset(1, -1)
  b.name:SetShadowColor(role("shade", 0.9))

  b.sub = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  b.sub:SetPoint("TOP", b.name, "BOTTOM", 0, -6)
  b.sub:SetWordWrap(true)
  b.sub:SetTextColor(inkR, inkG, inkB)
  b.sub:SetShadowOffset(1, -1)
  b.sub:SetShadowColor(role("shade", 0.9))

  -- Where it sits: filling `inside` (the number panel) with a small margin, so
  -- nothing beside the panel is covered; without one, in the middle of parent.
  function b:Place(inside)
    f:ClearAllPoints()
    local box = inside or parent
    local level = box.GetFrameLevel and box:GetFrameLevel()
    if type(level) == "number" then f:SetFrameLevel(level + 30) end
    local w = box.GetWidth and box:GetWidth()
    if type(w) ~= "number" or w < 60 then w = 344 end
    if inside then
      f:SetPoint("TOPLEFT", inside, "TOPLEFT", 4, -4)
      f:SetPoint("BOTTOMRIGHT", inside, "BOTTOMRIGHT", -4, 4)
      w = w - 8
    else
      w = math.min(360, w - 16)
      f:SetSize(w, 150)
      f:SetPoint("CENTER", parent, "CENTER", 0, 24)
    end
    self.name:SetWidth(w - 40)
    self.sub:SetWidth(w - 48)
  end

  -- coming in: fade up and settle from a little above
  local drop = f:CreateAnimationGroup()
  alpha(drop, 1, 0.2, 0, 1)
  move(drop, 1, 0, 0, 16)
  move(drop, 1, 0.3, 0, -16, "OUT")
  scale(drop, 2, 0.08, 1, 1.03, "OUT")
  scale(drop, 3, 0.12, 1.03, 1, "IN")
  b.drop = drop

  -- going: fade out, then hide
  local fade = f:CreateAnimationGroup()
  fade:SetToFinalAlpha(true)
  alpha(fade, 1, 0.35, 1, 0)
  fade:SetScript("OnFinished", function() if not b.shown then f:Hide() end end)
  b.fade = fade

  -- the coin burst: each coin flies out on its own line and fades, within the plate's reach
  b.coins = {}
  for i = 1, COINS do
    local c = f:CreateTexture(nil, "OVERLAY", nil, 2)
    c:SetAtlas(COIN)
    c:SetSize(16, 16)
    c:SetPoint("CENTER", f, "CENTER", 0, 0)
    c:SetAlpha(0)
    local angle = (i - 1) * (2 * math.pi / COINS) + 0.2
    local reach = 70 + (i % 3) * 30
    local cg = c:CreateAnimationGroup()
    cg:SetToFinalAlpha(true)
    local delay = 0.3 + (i % 4) * 0.04
    alpha(cg, 1, 0.05, 0, 1, delay)
    move(cg, 1, 0.9, math.cos(angle) * reach, math.sin(angle) * reach * 0.4, "OUT", delay)
    alpha(cg, 1, 0.45, 1, 0, delay + 0.5)
    local turn = anim(cg, "Rotation", 1, 0.9, nil, delay)
    turn:SetDegrees((i % 2 == 0) and 270 or -270)
    b.coins[i] = cg
  end

  function b:Stop()
    self.drop:Stop()
    self.fade:Stop()
    for _, g in ipairs(self.coins) do g:Stop() end
  end

  -- keep the banner, stop its motion (the switch went off)
  function b:Finish()
    running[self] = nil
    self:Stop()
    if self.shown then f:SetAlpha(1) end
  end

  function b:Dismiss(now)
    if not self.shown then return end
    self.shown = false
    self.token = self.token + 1
    running[self] = nil
    self.drop:Stop()
    for _, g in ipairs(self.coins) do g:Stop() end
    if not now and live(f) then
      self.fade:Stop()
      self.fade:Play()
    else
      self.fade:Stop()
      f:Hide()
    end
  end

  function b:Show(name, sub)
    self:Stop()
    self.token = self.token + 1
    self.shown = true
    self.name:SetText(name or "")
    self.sub:SetText(sub or "")
    f:SetAlpha(1)
    f:Show()
    if live(f) then
      running[self] = true
      self.drop:Play()
      for _, g in ipairs(self.coins) do g:Play() end
      RollFx.Sound("win")
    end
    local mine = self.token
    if _G.C_Timer then
      _G.C_Timer.After(RollFx.BANNER_TIME, function()
        if b.token == mine then b:Dismiss() end
      end)
    end
  end

  f:SetScript("OnMouseDown", function() b:Dismiss() end)
  -- the window closed or a fight began: the banner is gone
  f:SetScript("OnHide", function() if b.shown then b:Dismiss(true) end end)
  f:Hide()
  return b
end

function RollFx.Winner(parent, name, sub, inside)
  local b = banners[parent]
  if not b then
    b = buildBanner(parent)
    banners[parent] = b
  end
  b.inside = inside
  b:Place(inside)
  b:Show(name, sub)
  return b
end

-- The banner over parent, if one was ever made (for screens that clear it).
function RollFx.Banner(parent)
  return banners[parent]
end
