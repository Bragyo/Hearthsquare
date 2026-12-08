-- The Tutorial walkthrough (docs/SCREENS-PLAN.md, C3): the window is dimmed by
-- four dark panels around one real control (a spotlight), a gold ring with the
-- kit's soft glow pulses round it, and a small bubble beside it says what it
-- does, with "Step 2 of 5", Back, Next (Done on the last step) and Close.
-- It never acts for the player: the only thing it changes is the view (a tab).
-- The same bubble carries the first-time hint and the offer after a fight.
local _, HSQ = ...
local Tour = HSQ:NewModule("HelpTour")
local W, L, Help = HSQ.Widgets, HSQ.L, HSQ.Help

local HOLE_PAD, BUBBLE_W, FAR = 6, 270, 4000

Tour.active = false -- a tutorial is on screen
Tour.key = nil      -- its help key
Tour.steps = {}     -- the steps that can be shown, in order
Tour.index = 0
Tour.paused = nil   -- the key of a tutorial a fight closed
Tour.offering = false

local function num(v) return type(v) == "number" and v or nil end
local function skinned() return HSQ.Skin and HSQ.Skin:Enabled() end

---------------------------------------------------------------------------
-- Which steps can be shown
---------------------------------------------------------------------------
-- A step is shown when its control is registered and on screen. A step on
-- another tab (step.view) only needs its control to exist and not be hidden.
local function stepShows(step, here)
  if type(step) ~= "table" or type(step.at) ~= "string" then return false end
  local f = Help:AnchorFrame(step.at)
  if not f then return false end
  if step.view and step.view ~= here then
    local ok, v = pcall(f.IsShown, f)
    return ok and v == true
  end
  return Help:AnchorVisible(step.at)
end

function Tour:Usable(key)
  local entry = Help.entries[key]
  local out = {}
  if not entry then return out end
  local here = Help:CurrentKey()
  for _, s in ipairs(entry.steps) do
    if stepShows(s, here) then out[#out + 1] = s end
  end
  return out
end

function Tour:Available(key) return #self:Usable(key) end

---------------------------------------------------------------------------
-- The parts on screen
---------------------------------------------------------------------------
local function windowOf(frame)
  local f, depth = frame, 0
  while f and depth < 30 do
    local parent = f.GetParent and f:GetParent()
    if not parent or parent == UIParent then return f end
    f, depth = parent, depth + 1
  end
  return frame
end

local function escCloses(frame, onEsc)
  frame:EnableKeyboard(true)
  if frame.SetPropagateKeyboardInput then pcall(frame.SetPropagateKeyboardInput, frame, true) end
  frame:SetScript("OnKeyDown", function(self, key)
    local esc = key == "ESCAPE"
    if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not esc) end
    if esc then onEsc() end
  end)
end

-- The spotlight: a clipped layer over the window with four dark panels round
-- a hole, and the gold ring in the hole.
local function buildSpot()
  local o = CreateFrame("Frame", nil, UIParent)
  o:SetFrameStrata("DIALOG")
  if o.SetClipsChildren then pcall(o.SetClipsChildren, o, true) end
  o.hole = CreateFrame("Frame", nil, o)
  local function shade()
    local s = CreateFrame("Frame", nil, o)
    s:EnableMouse(true) -- the page around the lit control waits
    local t = s:CreateTexture(nil, "BACKGROUND")
    t:SetAllPoints()
    t:SetColorTexture(HSQ.Skin:Role("dim", 0.55))
    return s
  end
  local h = o.hole
  o.top, o.bottom, o.left, o.right = shade(), shade(), shade(), shade()
  o.top:SetPoint("BOTTOMLEFT", h, "TOPLEFT", -FAR, 0); o.top:SetPoint("BOTTOMRIGHT", h, "TOPRIGHT", FAR, 0); o.top:SetHeight(FAR)
  o.bottom:SetPoint("TOPLEFT", h, "BOTTOMLEFT", -FAR, 0); o.bottom:SetPoint("TOPRIGHT", h, "BOTTOMRIGHT", FAR, 0); o.bottom:SetHeight(FAR)
  o.left:SetPoint("TOPRIGHT", h, "TOPLEFT", 0, 0); o.left:SetPoint("BOTTOMRIGHT", h, "BOTTOMLEFT", 0, 0); o.left:SetWidth(FAR)
  o.right:SetPoint("TOPLEFT", h, "TOPRIGHT", 0, 0); o.right:SetPoint("BOTTOMLEFT", h, "BOTTOMRIGHT", 0, 0); o.right:SetWidth(FAR)
  -- the gold ring: a thin gold edge and the kit's soft glow
  o.glow = h:CreateTexture(nil, "BACKGROUND")
  local glow = HSQ.Skin and HSQ.Skin:Path("glow")
  if glow then o.glow:SetTexture(glow) else o.glow:SetColorTexture(HSQ.Skin:Role("chromeLine", 0.3)) end
  o.glow:SetBlendMode("ADD")
  o.glow:SetPoint("TOPLEFT", -12, 12); o.glow:SetPoint("BOTTOMRIGHT", 12, -12)
  local function edge(a, b, horizontal)
    local t = h:CreateTexture(nil, "OVERLAY")
    t:SetColorTexture(HSQ.Skin:Role("chromeLine", 0.95))
    t:SetPoint(a); t:SetPoint(b)
    if horizontal then t:SetHeight(2) else t:SetWidth(2) end
  end
  edge("TOPLEFT", "TOPRIGHT", true); edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
  edge("TOPLEFT", "BOTTOMLEFT", false); edge("TOPRIGHT", "BOTTOMRIGHT", false)
  local since = 0
  o:SetScript("OnUpdate", function(self, elapsed)
    local t = GetTime and GetTime() or 0
    self.glow:SetAlpha(0.45 + 0.35 * math.sin(t * 3.5))
    since = since + (tonumber(elapsed) or 0)
    if since < 0.25 then return end
    since = 0
    -- the control went away (the page changed): the tutorial stops
    if Tour.active and Tour.current and not Help:AnchorVisible(Tour.current.at) then Tour:Close() return end
    -- the introduction's control went away: it decides what to show instead
    local lit = Tour.lit
    if lit and lit.frame and lit.gone then
      local ok, v = pcall(lit.frame.IsVisible, lit.frame)
      if not (ok and v == true) then
        lit.frame = nil
        HSQ.SafeCall(lit.gone)
      end
    end
  end)
  o:Hide()
  return o
end

-- The caption bubble: parchment, the pointer on the side that faces the control.
local function buildBubble()
  local b = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  b:SetFrameStrata("DIALOG")
  b:SetFrameLevel(500)
  b:SetWidth(BUBBLE_W)
  b:SetClampedToScreen(true)
  b:EnableMouse(true)
  if skinned() then HSQ.Skin:Card(b) else W.DialogBackdrop(b) end
  b.pointer = b:CreateTexture(nil, "BACKGROUND", nil, -1)
  HSQ.HelpPanel.PointerArt(b.pointer)
  b.text = W.Text(b, "", "GameFontHighlight")
  b.text:SetPoint("TOPLEFT", 14, -14)
  b.text:SetWidth(BUBBLE_W - 28)
  b.text:SetWordWrap(true)
  b.count = W.Text(b, "", "GameFontDisableSmall")
  b.count:SetPoint("BOTTOMLEFT", 14, 44)
  b.buttons = {}
  for i = 1, 3 do
    local btn = W.Button(b, "", 70, nil, "stone")
    btn:SetHeight(22)
    b.buttons[i] = btn
  end
  escCloses(b, function() Tour:Escape() end)
  b:Hide()
  return b
end

local function fitButton(btn, text)
  btn:SetText(text)
  local fs = btn.GetFontString and btn:GetFontString()
  local w = num(fs and fs.GetStringWidth and fs:GetStringWidth())
  if not w or w <= 0 then w = HSQ.Util.Chars(text) * 7 end
  btn:SetWidth(math.max(60, math.floor(w + 24)))
end

-- Where the bubble goes: beside the control where there is room in the window.
local function side(target, win)
  local tl, tr, tb, tt = num(target:GetLeft()), num(target:GetRight()), num(target:GetBottom()), num(target:GetTop())
  local wl, wr, wb = num(win:GetLeft()), num(win:GetRight()), num(win:GetBottom())
  if not (tl and tr and tb and tt and wl and wr and wb) then return "right" end
  if wr - tr >= BUBBLE_W + 30 then return "right" end
  if tl - wl >= BUBBLE_W + 30 then return "left" end
  if tb - wb >= 150 then return "below" end
  return "above"
end

local PLACE = {
  right = { "LEFT", "RIGHT", 16, 0, "LEFT", "LEFT", -6, 0 },
  left = { "RIGHT", "LEFT", -16, 0, "RIGHT", "RIGHT", 6, 0 },
  below = { "TOP", "BOTTOM", 0, -16, "TOP", "TOP", 0, 6 },
  above = { "BOTTOM", "TOP", 0, 16, "BOTTOM", "BOTTOM", 0, -6 },
}

-- Show the bubble beside `target` (nil: in the middle of `over`, the main
-- window when that is nil too). buttons = { { text, style, fn } } from left to right.
function Tour:Bubble(target, text, count, buttons, over)
  local b = self.bubble
  if not b then b = buildBubble(); self.bubble = b end
  b.text:SetText(text or "")
  b.count:SetText(count or "")
  local th = num(b.text:GetStringHeight()) or 40
  b:SetHeight(math.max(96, math.ceil(th) + 76))
  local x = -12
  buttons = buttons or {}
  for i = 3, 1, -1 do
    local spec = buttons[i]
    local btn = b.buttons[i]
    if spec then
      fitButton(btn, spec.text)
      btn:SetStyle(spec.style or "stone")
      btn:SetScript("OnClick", spec.fn)
      btn:ClearAllPoints()
      btn:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", x, 12)
      x = x - (num(btn:GetWidth()) or 70) - 6
      btn:Show()
    else
      btn:Hide()
    end
  end
  b:ClearAllPoints()
  b.pointer:ClearAllPoints()
  if type(target) == "table" then
    local where = side(target, windowOf(target))
    local p = PLACE[where]
    b:SetPoint(p[1], target, p[2], p[3], p[4])
    b.pointer:SetPoint("CENTER", b, p[6], p[7], p[8])
    b.pointer:Show()
  else
    local MW = HSQ.MainWindow
    b:SetPoint("CENTER", (type(over) == "table" and over) or (MW and MW.frame) or UIParent, "CENTER", 0, 0)
    b.pointer:Hide()
  end
  b:Show()
  self.bubbleShown = true
  return b
end

function Tour:HideBubble()
  if self.bubble then self.bubble:Hide() end
  self.bubbleShown = false
end

-- Esc in the bubble: closes whatever it is showing.
function Tour:Escape()
  -- a stop of the introduction: Esc is its "Stop here"
  if HSQ.Intro and HSQ.Intro:Escape() then return end
  if self.active then self:Close()
  elseif HSQ.HelpPanel.hintMark then HSQ.HelpPanel:EndHint()
  else self:Close() end
end

---------------------------------------------------------------------------
-- The spotlight on one control
---------------------------------------------------------------------------
-- Dim `win` and leave a hole from `frame` to `to` (frame nil: no hole, the
-- whole window waits). Returns the spotlight and the window.
local function light(frame, to, win)
  local spot = Tour.spot
  if not spot then spot = buildSpot(); Tour.spot = spot end
  win = frame and windowOf(frame) or win
  spot:ClearAllPoints()
  spot:SetAllPoints(win)
  local level = num(win.GetFrameLevel and win:GetFrameLevel())
  if level then spot:SetFrameLevel(level + 100) end
  spot.hole:ClearAllPoints()
  if frame then
    spot.hole:SetPoint("TOPLEFT", frame, "TOPLEFT", -HOLE_PAD, HOLE_PAD)
    spot.hole:SetPoint("BOTTOMRIGHT", to or frame, "BOTTOMRIGHT", HOLE_PAD, -HOLE_PAD)
    spot.hole:SetAlpha(1)
  else
    spot.hole:SetPoint("CENTER", win, "CENTER", 0, 0)
    spot.hole:SetSize(1, 1)
    spot.hole:SetAlpha(0) -- no ring: nothing is pointed at
  end
  spot:Show()
  return spot, win
end

-- For the introduction (UI/Intro.lua): light a control in any window, or dim
-- the whole of `over` (the main window when nil) when `frame` is nil. gone() is
-- called once when the lit control leaves the screen. Returns the hole (to put
-- the bubble beside) and the window, or nil when there is nothing to dim.
function Tour:Light(frame, to, gone, over)
  if self.active then self:Close() end
  if type(frame) ~= "table" then
    frame, to = nil, nil
    local MW = HSQ.MainWindow
    over = (type(over) == "table" and over) or (MW and MW.frame)
    if type(over) ~= "table" then return nil end
  end
  local spot, win = light(frame, to, over)
  self.lit = { frame = frame, gone = type(gone) == "function" and gone or nil }
  return spot.hole, win
end

function Tour:Unlight()
  self.lit = nil
  if self.spot and not self.active then self.spot:Hide() end
end

---------------------------------------------------------------------------
-- Running a tutorial
---------------------------------------------------------------------------
-- Start the tutorial of a help key, at the step reached last time (or `from`).
-- Returns true, or false and why ("Nothing to show yet: ...").
function Tour:Start(key, from)
  local entry = Help.entries[key]
  if not entry then return false, HSQ.HelpPanel.NothingYet(nil) end
  local steps = self:Usable(key)
  if #steps < 2 then
    self.lastWhy = HSQ.HelpPanel.NothingYet(entry)
    return false, self.lastWhy
  end
  if HSQ.Intro then HSQ.Intro:Close() end -- one walk at a time
  if self.active then self:Close() end
  self.key, self.steps, self.active = key, steps, true
  self.paused, self.offering = nil, false
  local start = tonumber(from) or Help:Step(key) or 1
  self.index = math.max(1, math.min(#steps, start))
  self:ShowStep()
  return true
end

function Tour:ShowStep()
  local step = self.steps[self.index]
  if not step then return self:Finish() end
  -- a control on another tab: show that tab first (a view change only)
  if step.view and step.view ~= Help:CurrentKey() then Help:GoTo(step.view) end
  if not Help:AnchorVisible(step.at) then
    -- gone since the start: skip it
    table.remove(self.steps, self.index)
    if #self.steps < 1 then return self:Close() end
    if self.index > #self.steps then return self:Finish() end
    return self:ShowStep()
  end
  self.current = step
  Help:SetStep(self.key, self.index)
  local frame, to = Help:AnchorFrame(step.at)
  self.lit = nil
  local spot, win = light(frame, to)
  local last = self.index >= #self.steps
  local buttons = {
    { text = L["Close"], style = "quiet", fn = function() Tour:Close() end },
    { text = last and L["Done"] or L["Next"], style = "crimson", fn = function() Tour:Next() end },
  }
  if self.index > 1 then table.insert(buttons, 2, { text = L["Back"], style = "stone", fn = function() Tour:Back() end }) end
  self:Bubble(spot.hole, step.text, string.format(L["Step %d of %d"], self.index, #self.steps), buttons)
  self:WatchWindow(win)
end

-- The tutorial stops when its window closes.
function Tour:WatchWindow(win)
  if type(win) ~= "table" or rawget(win, "hsqTourWatch") then return end
  rawset(win, "hsqTourWatch", true)
  win:HookScript("OnHide", function() if Tour.active then Tour:Close() end end)
end

function Tour:Next()
  if not self.active then return end
  if self.index >= #self.steps then return self:Finish() end
  self.index = self.index + 1
  self:ShowStep()
end

function Tour:Back()
  if not self.active or self.index <= 1 then return end
  self.index = self.index - 1
  self:ShowStep()
end

function Tour:Finish()
  local key = self.key
  self:Close()
  if key then Help:MarkDone(key) end
end

-- Close (the step reached stays saved, so the tutorial can continue later).
function Tour:Close()
  self.active = false
  self.current = nil
  self.paused, self.offering = nil, false
  if self.spot then self.spot:Hide() end
  self:HideBubble()
end

-- After a fight: carry on where the tutorial stopped.
function Tour:Continue()
  local key, at = self.paused, self.pausedIndex
  self.paused, self.offering = nil, false
  self:HideBubble()
  if key then return self:Start(key, at) end
  return false
end

function Tour:OnEnable()
  -- a fight closes the tutorial and the panel; afterwards it offers to go on
  HSQ:OnWoW("PLAYER_REGEN_DISABLED", function()
    if HSQ.HelpPanel.hintMark then HSQ.HelpPanel:EndHint() end
    if HSQ.HelpPanel.open then HSQ.HelpPanel:Close() end
    if self.active then
      local key, at = self.key, self.index
      self:Close()
      self.paused, self.pausedIndex = key, at
    elseif self.offering then
      self:HideBubble()
      self.offering = false
    end
  end)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function()
    if not self.paused then return end
    self.offering = true
    local MW = HSQ.MainWindow
    if MW and MW.frame and MW.frame:IsShown() then
      self:Bubble(nil, L["The fight is over."], nil, {
        { text = L["Close"], style = "quiet", fn = function() Tour:Close() end },
        { text = L["Continue the tutorial"], style = "crimson", fn = function() Tour:Continue() end },
      })
    end
  end)
end
