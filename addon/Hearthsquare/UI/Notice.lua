-- The notice of the new look (docs/MILESTONES-PLAN.md, Round 7): a gold medal with
-- what happened, the name and the news beside it on a plank in the class color, one
-- thin gold line. Top middle, gone after four seconds, never in a fight.
--
-- And the rule for everything that pops up by itself (the user, 2026-12-25: "not have
-- multiple screens open at the same time"): one at a time. UI/Notify.lua and
-- UI/MilestoneToast.lua send their notices here and ask Notice:Free() first; a pop-up
-- window signs up with Notice:Window(frame), and the one that opens closes the others.
-- Classic keeps its own notices: there Notice:On() is false and nothing here runs.
-- A plain table, not a module.
local _, HSQ = ...
local Notice = {}
HSQ.Notice = Notice
local W = HSQ.Widgets

Notice.TOP = 40            -- how far below the top of the screen
Notice.LIFE, Notice.FADE = 4, 0.5
Notice.LONG_LIFE = 20      -- one with more to read, or with a button to press
Notice.GIVE_WAY = 8        -- a long one goes after this when another one waits
local DISC, IN = 56, 5     -- the medal, and how far the plank stands in from its top and foot
local TEXT_X, TEXT_R = DISC + 10, 14
local NARROW, WIDE = 236, 390
local HOUSE = "HOUSE"      -- the stain of a notice that is about nobody (UI/HallKit.lua)

-- What happened -> the medal's picture.
local MEDALS = { level = "level-up", loot = "rare-loot", wish = "wish-granted", prof = "profession-master", recipe = "new-recipe",
  rep = "reputation", kill = "boss-kill", ["title"] = "title-earned", rank = "promotion" }
function Notice.Medal(kind) return MEDALS[kind] and W.Thing(MEDALS[kind]) or nil end

function Notice:On() return W.Hall() ~= nil end

local function num(v, other) return type(v) == "number" and v or other end

---------------------------------------------------------------------------
-- One at a time
---------------------------------------------------------------------------
local frame, cur            -- the frame, and the notice on it (nil: none is up)
local token, born, hover = 0, 0, false
local windows = {}

-- Is a pop-up window open?
function Notice:WindowOpen()
  for _, f in ipairs(windows) do if f:IsVisible() then return true end end
  return false
end

-- Is a notice up, or the big banner?
function Notice:Busy()
  if cur then return true end
  local T = HSQ.MilestoneToast
  return T ~= nil and T.BannerUp ~= nil and T:BannerUp() or false
end

function Notice:Free() return not self:Busy() and not self:WindowOpen() end

-- A window that may come up by itself (or from a pop-up): when it opens, every other
-- one closes and the notice on screen steps aside. Call it when the window is built.
function Notice:Window(f)
  windows[#windows + 1] = f
  local function opened()
    if not Notice:On() then return end
    for _, o in ipairs(windows) do if o ~= f and o:IsShown() then o:Hide() end end
    Notice:StepAside()
  end
  f:HookScript("OnShow", opened)
  if f:IsShown() then opened() end -- (a frame is born shown)
end

---------------------------------------------------------------------------
-- The frame
---------------------------------------------------------------------------
local function round(t)
  local mask = frame:CreateMaskTexture()
  mask:SetAllPoints(t)
  mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
  t:AddMaskTexture(mask)
end

local function hold()
  hover = true
  if frame.fading then
    frame.fading = nil
    frame:SetScript("OnUpdate", nil)
    frame:SetAlpha(1)
    Notice:Tick()
  end
  frame:Tray()
end
local function letGo()
  hover = false
  -- (from the plank to a button under it the mouse leaves one and enters the other)
  C_Timer.After(0.15, function() if cur and not hover then frame:Tray() end end)
end

local function button(i)
  local b = frame.buttons[i]
  if b then return b end
  b = W.Button(frame, "", 84, nil, "crimson")
  b:SetHeight(20)
  b:SetScript("OnClick", function(self)
    local n, d = cur, self.def
    if not n or not d or self.done then return end
    n.seen = true
    if not d.stay then
      Notice:Over(true)
    elseif d.after then
      self.done = true
      self:SetText(d.after)
      W.WidenToWords(self)
      self:Disable()
    end
    HSQ.SafeCall(d.onClick)
  end)
  b:HookScript("OnEnter", hold)
  b:HookScript("OnLeave", letGo)
  frame.buttons[i] = b
  return b
end

local function build()
  local Skin = HSQ.Skin
  frame = CreateFrame("Button", nil, UIParent)
  local f = frame
  f:SetSize(NARROW, DISC)
  f:SetPoint("TOP", UIParent, "TOP", 0, -Notice.TOP)
  f:SetFrameStrata("DIALOG")
  Skin:MarkParchment(f)
  f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  -- the medal: a dark disc, the picture on it, the gold ring round both
  f.disc = f:CreateTexture(nil, "ARTWORK", nil, 1)
  f.disc:SetSize(DISC, DISC)
  f.disc:SetPoint("TOPLEFT")
  f.disc:SetTexture("Interface\\Buttons\\WHITE8X8")
  f.disc:SetVertexColor(Skin:Role("panel", 1))
  round(f.disc)
  f.art = f:CreateTexture(nil, "ARTWORK", nil, 2)
  f.art:SetPoint("CENTER", f.disc, "CENTER", 0, 0)
  f.photo = f:CreateTexture(nil, "ARTWORK", nil, 2)
  f.photo:SetPoint("CENTER", f.disc, "CENTER", 0, 0)
  f.photo:SetSize(DISC - 8, DISC - 8)
  round(f.photo)
  f.ring = f:CreateTexture(nil, "ARTWORK", nil, 3)
  f.ring:SetTexture(Skin:Path("ring"))
  f.ring:SetAllPoints(f.disc)
  f.title = W.Text(f, "", "GameFontNormalLarge", "LEFT")
  f.title:SetPoint("TOPLEFT", TEXT_X, -(IN + 6))
  f.title:SetWordWrap(false)
  f.line = W.Text(f, "", "GameFontHighlight", "LEFT")
  f.line:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -2)
  f.line:SetWordWrap(true)
  f.foot = f:CreateTexture(nil, "BORDER", nil, 7)
  f.foot:SetHeight(2)
  f.buttons = {}
  -- The buttons hang under the plank: always for a notice that asks something, else
  -- only while the mouse is on it.
  function f:Tray()
    local n = cur
    local x = TEXT_X
    for i = 1, math.max(#self.buttons, n and #n.buttons or 0) do
      local d = n and n.buttons[i]
      local show = d ~= nil and (hover or not d.stay)
      if show or self.buttons[i] then
        local b = button(i)
        b:SetShown(show)
        if show then
          if b.def ~= d then
            b.def, b.done = d, false
            b:SetText(d.text)
            W.WidenToWords(b)
            b:Enable()
          end
          b:ClearAllPoints()
          b:SetPoint("TOPLEFT", self, "BOTTOMLEFT", x, 4)
          x = x + num(b:GetWidth(), 84) + 6
        end
      end
    end
  end
  f:SetScript("OnClick", function(_, which)
    local fn = cur and which ~= "RightButton" and cur.onClick
    Notice:Over(true)
    if type(fn) == "function" then HSQ.SafeCall(fn) end
  end)
  f:SetScript("OnEnter", hold)
  f:SetScript("OnLeave", letGo)
  local g = f:CreateAnimationGroup()
  local a = g:CreateAnimation("Alpha")
  a:SetOrder(1); a:SetDuration(0.2); a:SetFromAlpha(0); a:SetToAlpha(1)
  f.intro = g
  f:Hide()
end

local function fill(n)
  local f, Kit = frame, W.Hall()
  local class = n.class and Kit.Stain(n.class) and n.class or HOUSE
  -- the plank starts behind the medal's middle and grows with the words
  Kit:Person(f, class, { name = f.title, icon = f.disc, words = { f.line } })
  local p = f.plank
  for _, t in ipairs({ p.wood, p.stain, p.shade, p.warm }) do
    t:ClearAllPoints()
    t:SetPoint("TOPLEFT", f, "TOPLEFT", DISC / 2, -IN)
    t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, IN)
  end
  if p.glow then p.glow:Hide() end
  f.foot:ClearAllPoints()
  f.foot:SetPoint("BOTTOMLEFT", p.wood, "BOTTOMLEFT", 0, 0)
  f.foot:SetPoint("BOTTOMRIGHT", p.wood, "BOTTOMRIGHT", 0, 0)
  -- (a friend's line is Battle.net blue, a guildmate's gold)
  local who = n.who == "friend" and HSQ.MilestoneToast and HSQ.MilestoneToast.WHO_COLORS.friend
  if who then f.foot:SetColorTexture(who[1], who[2], who[3], 1) else f.foot:SetColorTexture(HSQ.Skin:Role("chromeGold", 1)) end
  -- the picture: ours stands on the dark disc, a picture of the game fills it
  local ours = n.medal or (type(n.icon) == "string" and n.icon:find("Hearthsquare", 1, true) and n.icon) or nil
  f.art:SetShown(ours ~= nil)
  f.photo:SetShown(ours == nil)
  if ours then
    f.art:SetTexture(ours)
    f.art:SetSize(n.medal and 38 or 30, n.medal and 38 or 30)
  else
    f.photo:SetTexture(n.icon or HSQ.Theme.NEUTRAL_ICON)
  end
  f.titleText, f.lineText = tostring(n.title or ""), tostring(n.line or "")
  f.title:SetText(f.titleText)
  f.line:SetText(f.lineText)
  if n.class then f.line:SetTextColor(HSQ.Skin:Role("chromeGold")) end
  -- as wide as its words, a long text on more lines
  f.title:SetWidth(0); f.line:SetWidth(0)
  local words = math.max(num(f.title:GetStringWidth(), 0), num(f.line:GetStringWidth(), 0))
  local w = math.max(NARROW, math.min(WIDE, math.ceil(words) + 2 + TEXT_X + TEXT_R))
  f.title:SetWidth(w - TEXT_X - TEXT_R)
  f.line:SetWidth(w - TEXT_X - TEXT_R)
  if f.line.SetMaxLines then f.line:SetMaxLines(n.long and 8 or 2) end
  local h = num(f.title:GetStringHeight(), 14) + 2 + num(f.line:GetStringHeight(), 12) + 2 * IN + 13
  f:SetSize(w, math.max(DISC, math.min(180, math.ceil(h))))
end

---------------------------------------------------------------------------
-- Life (C_Timer, so it also ends while the interface is hidden)
---------------------------------------------------------------------------
local function fade(self)
  self:SetAlpha(math.max(0, 1 - (GetTime() - self.fading) / Notice.FADE))
end

function Notice:Tick()
  token = token + 1
  local mine = token
  local function look()
    if token ~= mine or not cur then return end
    local N = HSQ.Notify
    local life = cur.long and Notice.LONG_LIFE or Notice.LIFE
    if cur.long and N and N:Held() > 0 then life = Notice.GIVE_WAY end
    local left = born + life - GetTime()
    if hover or left > 0.05 then return C_Timer.After(hover and 1 or math.min(1, left), look) end
    frame.fading = GetTime()
    frame:SetScript("OnUpdate", fade)
    C_Timer.After(Notice.FADE, function() if token == mine and frame.fading then Notice:Over(false) end end)
  end
  look()
end

-- Shows a notice. n: { title, line, class, who = "friend", medal = our picture or icon = any,
--   long = true, onClick, buttons = { { text, onClick, stay = true, after = text } },
--   onGone(seen) once it is over, aside(age) when a fight or a window sends it away }
-- One that is still up goes first.
function Notice:Show(n)
  if type(n) ~= "table" or not self:On() then return false end
  if cur then self:StepAside() end
  if not frame then build() end
  n.buttons = n.buttons or {}
  cur, born, hover = n, GetTime(), false
  frame.fading = nil
  frame:SetScript("OnUpdate", nil)
  fill(n)
  frame:SetAlpha(1)
  frame:Show()
  frame:Tray()
  if not (_G.InCombatLockdown and _G.InCombatLockdown()) then frame.intro:Stop(); frame.intro:Play() end
  if HSQ.Notify then HSQ.Notify:Sound() end
  self:Tick()
  return true
end

-- It is over. seen: the player clicked it.
function Notice:Over(seen)
  local n = cur
  if not n then return end
  cur, hover = nil, false
  token = token + 1
  frame.fading = nil
  frame:SetScript("OnUpdate", nil)
  frame:Hide()
  if type(n.onGone) == "function" then HSQ.SafeCall(n.onGone, seen == true or n.seen == true) end
end

-- A fight or a window: the notice goes at once, and its owner hears for how long it was up.
function Notice:StepAside()
  local n = cur
  if not n then return end
  local age = GetTime() - born
  self:Over(false)
  if type(n.aside) == "function" and not n.seen then HSQ.SafeCall(n.aside, age) end
end

function Notice:Current() return cur, frame end
