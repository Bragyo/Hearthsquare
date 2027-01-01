-- The milestone notices (docs/MILESTONES-PLAN.md): the cheer, a notice edged in the moment's color,
-- and the banner, the game's boss banner for the grand moments (blue for a friend).
-- Both pop up just above the middle of the screen for a few seconds (Round 6: the user,
-- 2026-12-12, "pop up on the center middle breifly"); the banner and the cheers take turns.
-- Guild/Milestones.lua decides what to show and when (never in a fight) and calls
--   MilestoneToast:Room(grand)  true when one more notice of that size fits
--   MilestoneToast:Show(view)   shows a view from Milestones:View(moment)
-- When a notice is over it calls view.onGone(seen): seen is true when the player clicked
-- it (away, or its Cheer or Whisper), false when it went by itself. The core puts a moment
-- that was not seen into the recent moments box.
-- A plain table, not a module: it registers no events.
local _, HSQ = ...
local Toast = HSQ.MilestoneToast or {}
HSQ.MilestoneToast = Toast
local W, L = HSQ.Widgets, HSQ.L

Toast.MAX_CHEERS, Toast.MAX_BANNERS = 2, 1
-- How long a notice stays, and its fade (the user, 2026-12-12: 5 seconds; it was 12 and 10
-- from "I want it to linger" of 2026-12-08. The mouse over a notice still holds it).
Toast.CHEER_LIFE, Toast.BANNER_LIFE, Toast.FADE = 5, 5, 0.8
local CHEER_W, CHEER_H, CHEER_TALL, CHEER_GAP = 380, 76, 96, 8
local BANNER_W, BANNER_H = 440, 224
-- Where they stand: bottom edges above the screen's centre, so the character stays clear.
-- Two tall cheers end 320 above the centre and the banner 324: both fit on the smallest
-- screen (384 from the centre to the top in the game's own units).
Toast.LAYOUT = { cheerBottom = 120, cheerGap = CHEER_GAP, cheerTall = CHEER_TALL, bannerBottom = 100, bannerHeight = BANNER_H }

-- Where each notice stands: { cheers = { y, ... }, banners = { y, ... } }, each y the height
-- of its bottom edge above the screen's centre. heights: the cheers' heights, oldest first.
function Toast.Places(heights, banners)
  local out = { cheers = {}, banners = {} }
  local y = Toast.LAYOUT.cheerBottom
  for i, h in ipairs(heights or {}) do
    out.cheers[i] = y
    y = y + (type(h) == "number" and h or CHEER_H) + CHEER_GAP
  end
  for i = 1, banners or 0 do out.banners[i] = Toast.LAYOUT.bannerBottom end
  return out
end

-- Each kind of moment has its own color (the user, 2026-12-08: "different colors
-- for different events"): the notice's edges, its stripe, its sheen and the
-- banner's glow. The tag over the name has the color of who it is.
Toast.EVENT_COLORS = {
  level = { 1, 0.82, 0.2 },    -- gold
  loot = { 0.69, 0.38, 1 },    -- epic purple
  prof = { 0.3, 0.85, 0.4 },   -- green
  rep = { 0.25, 0.85, 0.85 },  -- teal
  title = { 1, 0.55, 0.1 },    -- orange
  rank = { 0.8, 0.84, 0.92 },  -- silver
  kill = { 1, 0.3, 0.25 },     -- red
}
Toast.WHO_COLORS = {
  guild = { 0.25, 1, 0.25 },   -- the game's guild chat green
  friend = { 0, 0.66, 1 },     -- Battle.net blue
}
-- The banner's own art: a guildmate's is the game's gold, a friend's is tinted
-- Battle.net blue (the user, 2026-12-09: friends get the banner too, "but i want
-- it to show a difference").
Toast.BANNER_TINTS = {
  guild = { 1, 1, 1 },
  friend = { 0.5, 0.75, 1 },
}

function Toast.ColorOf(view)
  return Toast.EVENT_COLORS[view and view.group] or Toast.EVENT_COLORS.level
end
local PIC, ART = 38, 36
local INTRO, SHEEN_TIME = 0.25, 0.9

-- The game's art (each checked on WoW: Forever with the wow tools).
local RING = "adventures-ring-gold"
local ART_BORDER = "loottoast-itemborder-gold"
local SHEEN, GLOW, FLASH = "loottoast-sheen", "loottoast-glow", "Toast-Flash"
local BANNER_TOP, BANNER_MID, BANNER_BOTTOM = "BossBanner-BgBanner-Top", "BossBanner-BgBanner-Mid", "BossBanner-BgBanner-Bottom"
local FILL_TOP, FILL_BOTTOM = "BossBanner-TopFillagree", "BossBanner-BottomFillagree"
local FILL_LEFT, FILL_RIGHT = "BossBanner-LeftFillagree", "BossBanner-RightFillagree"

-- The game's sound kits: SOUNDKIT name, with its number for a client without the table
-- (each found in the client's SoundKitConstants.lua).
-- Toned down (the user, 2026-12-11: "not so loud with the noise"): a small notice
-- plays the game's soft toast sound whatever its kind, and the banner one chime.
-- The boss fanfare, the legendary fanfare and the other loud toasts are gone.
local SOUNDS = {
  banner = { "UI_EPICLOOT_TOAST", 31578 },
  plain = { "UI_BNET_TOAST", 18019 },
}

local shown = { cheer = {}, banner = {} }
local pools = { cheer = {}, banner = {} }

local function role(name, alpha)
  if HSQ.Skin then return HSQ.Skin:Role(name, alpha) end
  return 1, 1, 1, alpha or 1
end

---------------------------------------------------------------------------
-- Small animation builders (as in UI/RollFx.lua)
---------------------------------------------------------------------------
local function anim(group, kind, order, duration, smoothing, delay)
  local a = group:CreateAnimation(kind)
  a:SetOrder(order or 1)
  a:SetDuration(duration)
  if smoothing then a:SetSmoothing(smoothing) end
  if delay then a:SetStartDelay(delay) end
  return a
end

local function scale(group, order, duration, from, to, smoothing, delay)
  local a = anim(group, "Scale", order, duration, smoothing, delay)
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

local function inCombat()
  return _G.InCombatLockdown ~= nil and _G.InCombatLockdown() and true or false
end

-- Play a group only when it can run; a light that only shows while it moves
-- starts and ends at alpha 0, so a group that never runs leaves the end state.
local function play(group)
  if group and not inCombat() then group:Stop(); group:Play() end
end

local function stopAll(f)
  for _, g in ipairs(f.groups or {}) do g:Stop() end
end

---------------------------------------------------------------------------
-- Sound
---------------------------------------------------------------------------
function Toast.SoundFor(view)
  if type(view) == "table" and view.grand then return SOUNDS.banner end
  return SOUNDS.plain
end

-- Through Notify:Sound: never in a fight, and one sound for several notices at once.
local function sound(view)
  local N = HSQ.Notify
  if not (N and N.Sound) then return false end
  local s = Toast.SoundFor(view)
  local kit = type(_G.SOUNDKIT) == "table" and _G.SOUNDKIT[s[1]] or s[2]
  return N:Sound(kit)
end

---------------------------------------------------------------------------
-- Life: in, stay, fade, gone (driven by C_Timer, so a hidden or paused frame
-- still goes away; OnUpdate only paints the fade)
---------------------------------------------------------------------------
local relayout, release

local function fadeStep(self)
  if not self.fading then return end
  local a = 1 - (GetTime() - self.fading) / Toast.FADE
  self:SetAlpha(a > 0 and a or 0)
end

local schedule

local function startFade(f)
  if not f.view or f.fading then return end
  f.fading = GetTime()
  f:SetScript("OnUpdate", fadeStep)
  local mine = f.token
  C_Timer.After(Toast.FADE, function()
    if f.token == mine and f.fading then release(f) end
  end)
end

schedule = function(f, seconds)
  f.token = f.token + 1
  local mine = f.token
  C_Timer.After(seconds, function()
    if f.token ~= mine or not f.view then return end
    if f.hover then schedule(f, 1) else startFade(f) end
  end)
end

-- The mouse is over the notice (or its button): it stays.
local function hold(f)
  f.hover = true
  if f.fading then
    f.fading = nil
    f:SetScript("OnUpdate", nil)
    f:SetAlpha(1)
    schedule(f, 1)
  end
end

local function letGo(f) f.hover = false end

-- The notice is over. seen: the player clicked it away (or answered it with Cheer or
-- Whisper before it went); the view's owner is told last, when the frame is free again.
release = function(f, seen)
  local view = f.view
  if not view then return end
  seen = (seen == true or f.seen == true)
  local list = shown[f.kind]
  for i, x in ipairs(list) do if x == f then table.remove(list, i) break end end
  f.token = f.token + 1
  f.view, f.fading, f.hover, f.seen = nil, nil, nil, nil
  stopAll(f)
  f:SetScript("OnUpdate", nil)
  f:Hide()
  local pool = pools[f.kind]
  pool[#pool + 1] = f
  relayout()
  if type(view.onGone) == "function" then HSQ.SafeCall(view.onGone, seen) end
end

relayout = function()
  local heights = {}
  for i, f in ipairs(shown.cheer) do heights[i] = f.tall or CHEER_H end
  local at = Toast.Places(heights, #shown.banner)
  for i, f in ipairs(shown.cheer) do
    f:ClearAllPoints()
    f:SetPoint("BOTTOM", UIParent, "CENTER", 0, at.cheers[i])
    f.placedAt = at.cheers[i]
  end
  for i, f in ipairs(shown.banner) do
    f:ClearAllPoints()
    f:SetPoint("BOTTOM", UIParent, "CENTER", 0, at.banners[i])
    f.placedAt = at.banners[i]
  end
end

-- A click on the notice runs its action and closes it; a right click only closes it.
-- Either way the player has seen it.
local function onClick(self, button)
  local view = self.view
  if not view then return end
  local fn = button ~= "RightButton" and view.onClick or nil
  release(self, true)
  if type(fn) == "function" then HSQ.SafeCall(fn) end
end

---------------------------------------------------------------------------
-- Shared parts
---------------------------------------------------------------------------
-- The class picture (or the moment's picture) in a gold ring.
local function portrait(f, size)
  local pic = f:CreateTexture(nil, "ARTWORK")
  pic:SetSize(size, size)
  local ring = f:CreateTexture(nil, "OVERLAY")
  ring:SetAtlas(RING)
  ring:SetSize(size + 12, size + 12)
  ring:SetPoint("CENTER", pic, "CENTER", 0, 0)
  return pic, ring
end

local function setPortrait(pic, view)
  local MC = HSQ.MemberCard
  if view.class and MC and MC.ClassIcon then
    MC.ClassIcon(pic, view.class)
  else
    pic:SetTexture(view.icon or (HSQ.Theme and HSQ.Theme.NEUTRAL_ICON) or "Interface\\Icons\\INV_Misc_QuestionMark")
    if view.iconWhole then pic:SetTexCoord(0, 1, 0, 1) else pic:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
  end
end

-- The name in its class color (a class color is the game's own: RAID_CLASS_COLORS).
local function setTitle(f, view, r, g, b)
  local text = tostring(view.title or "")
  local MC = HSQ.MemberCard
  f.title:SetTextColor(r, g, b)
  if view.class and MC and MC.ClassColor then
    f.title:SetText(MC.ClassColor(view.class) .. text .. "|r")
  else
    f.title:SetText(text)
  end
  f.titleText = text
end

-- A picture inside the words of a button slips away from them on a notice that moves in
-- (seen in the game, 2026-12-28: "Whisper" hung over the edge of its button). So on a
-- notice the sign is a picture of its own at the button's left, beside plain words.
local function signBeside(b)
  local Kit = HSQ.HallKit
  local path = b.rawText and b.sign and Kit and Kit.Sign(b.sign)
  if not path then return end
  Kit:SetSign(b, false)
  b.signPic = b:CreateTexture(nil, "ARTWORK")
  b.signPic:SetTexture(path)
  b.signPic:SetSize(14, 14)
  b.signPic:SetPoint("LEFT", 8, 0)
end
local function fitWords(b) W.WidenToWords(b, b.signPic and 52 or nil) end

-- The Cheer button: one click sends one cheer, then it says so and rests.
local function cheerButton(f, style)
  local b = W.Button(f, L["Cheer"], 72, nil, style)
  b:SetHeight(20)
  signBeside(b)
  fitWords(b)
  b:SetScript("OnClick", function(self)
    local view = f.view
    if self.done or not view then return end
    self.done = true
    f.seen = true -- (answered: the recent moments box does not bring it again)
    local M = HSQ.Milestones
    if M and M.Cheer then HSQ.SafeCall(M.Cheer, M, view.moment) end
    self:SetText(L["Cheered"])
    fitWords(self)
    self:Disable()
  end)
  b:HookScript("OnEnter", function() hold(f) end)
  b:HookScript("OnLeave", function() letGo(f) end)
  return b
end

local function resetCheer(f, view)
  local b = f.cheer
  if not b then return end
  b.done = false
  b:SetText(L["Cheer"])
  fitWords(b)
  b:Enable()
  b:SetShown(view.canCheer and true or false)
end

-- The Whisper button: opens the chat box to whisper them; the notice stays.
local function whisperButton(f)
  local b = W.Button(f, L["Whisper"], 72, nil, "stone")
  b:SetHeight(20)
  signBeside(b)
  fitWords(b)
  b:SetScript("OnClick", function()
    local view = f.view
    if view then f.seen = true end -- (answered: the recent moments box does not bring it again)
    if view and type(view.whisper) == "function" then HSQ.SafeCall(view.whisper) end
  end)
  b:HookScript("OnEnter", function() hold(f) end)
  b:HookScript("OnLeave", function() letGo(f) end)
  return b
end

-- Who it is, over the name: "Guildmate" in guild green, a friend in Battle.net blue.
local function setTag(f, view)
  local c = Toast.WHO_COLORS[view.who]
  if c and view.tag then
    f.tagText = tostring(view.tag)
    f.tag:SetText(f.tagText)
    f.tag:SetTextColor(c[1], c[2], c[3])
    f.tag:Show()
  else
    f.tagText = nil
    f.tag:SetText("")
    f.tag:Hide()
  end
end

local function frameBase(kind)
  local f = CreateFrame("Button", nil, UIParent, kind == "cheer" and "BackdropTemplate" or nil)
  f.kind, f.token, f.groups = kind, 0, {}
  f:SetFrameStrata("DIALOG")
  f:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  f:SetScript("OnClick", onClick)
  f:SetScript("OnEnter", hold)
  f:SetScript("OnLeave", letGo)
  f:Hide()
  return f
end

---------------------------------------------------------------------------
-- The cheer
---------------------------------------------------------------------------
local function makeCheer()
  local f = frameBase("cheer")
  f:SetSize(CHEER_W, CHEER_H)
  if HSQ.Skin and HSQ.Skin:Enabled() then
    HSQ.Skin:Dialog(f, { corner = 16 })
  elseif f.SetBackdrop then
    f:SetBackdrop({ bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
      edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 14,
      insets = { left = 3, right = 3, top = 3, bottom = 3 } })
  end
  if HSQ.Skin then HSQ.Skin:MarkDark(f) end
  -- the edge in the moment's color: lines along the top and the bottom, and a
  -- stripe down the left side (colored in fillCheer)
  f.edges = {}
  for _, side in ipairs({ "TOP", "BOTTOM" }) do
    local line = f:CreateTexture(nil, "ARTWORK", nil, 2)
    line:SetColorTexture(role("trimLine"))
    line:SetHeight(2)
    local y = side == "TOP" and -4 or 4
    line:SetPoint(side .. "LEFT", f, side .. "LEFT", 12, y)
    line:SetPoint(side .. "RIGHT", f, side .. "RIGHT", -12, y)
    f.edges[#f.edges + 1] = line
  end
  f.stripe = f:CreateTexture(nil, "ARTWORK", nil, 2)
  f.stripe:SetColorTexture(role("trimLine"))
  f.stripe:SetWidth(3)
  f.stripe:SetPoint("TOPLEFT", f, "TOPLEFT", 5, -8)
  f.stripe:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 5, 8)
  f.pic, f.ring = portrait(f, PIC)
  f.pic:SetPoint("LEFT", f, "LEFT", 16, 0)

  f.art = f:CreateTexture(nil, "ARTWORK")
  f.art:SetSize(ART, ART)
  f.art:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -12)
  f.artBorder = f:CreateTexture(nil, "OVERLAY")
  f.artBorder:SetAtlas(ART_BORDER)
  f.artBorder:SetSize(ART + 8, ART + 8)
  f.artBorder:SetPoint("CENTER", f.art, "CENTER", 0, 0)

  f.tag = W.Text(f, "", "GameFontNormalSmall")
  f.tag:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + PIC + 14, -10)
  f.tag:SetJustifyH("LEFT")
  f.tag:SetWordWrap(false)
  f.title = W.Text(f, "", "GameFontNormal")
  f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 16 + PIC + 14, -24)
  f.title:SetJustifyH("LEFT")
  f.title:SetWordWrap(false)
  f.body = W.Text(f, "", "GameFontHighlightSmall")
  f.body:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -4)
  f.body:SetJustifyH("LEFT")
  f.body:SetWordWrap(true)
  if f.body.SetMaxLines then f.body:SetMaxLines(2) end

  f.cheer = cheerButton(f, "crimson")
  f.cheer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 9)
  f.whisper = whisperButton(f)

  -- the sheen: one sweep of gold light from left to right
  f.sheen = f:CreateTexture(nil, "OVERLAY", nil, 3)
  f.sheen:SetAtlas(SHEEN)
  f.sheen:SetBlendMode("ADD")
  f.sheen:SetSize(110, CHEER_H - 10)
  f.sheen:SetPoint("LEFT", f, "LEFT", 6, 0)
  f.sheen:SetAlpha(0)
  local sg = f.sheen:CreateAnimationGroup()
  sg:SetToFinalAlpha(true)
  alpha(sg, 1, 0.15, 0, 0.7, INTRO)
  move(sg, 1, SHEEN_TIME, CHEER_W - 122, 0, "IN_OUT", INTRO)
  alpha(sg, 1, 0.3, 0.7, 0, INTRO + SHEEN_TIME - 0.3)
  f.sheenGroup = sg

  -- coming in: up from below while it fades in
  local intro = f:CreateAnimationGroup()
  move(intro, 1, 0, 0, -24)
  move(intro, 1, INTRO, 0, 24, "OUT")
  alpha(intro, 1, INTRO, 0, 1)
  f.intro = intro
  f.groups = { intro, sg }
  return f
end

local function fillCheer(f, view)
  setPortrait(f.pic, view)
  local hasArt = view.class ~= nil and view.icon ~= nil
  if hasArt then
    f.art:SetTexture(view.icon)
    -- (our own icons are drawn whole; a game icon loses its grey edge inside the border)
    if view.iconWhole then f.art:SetTexCoord(0, 1, 0, 1) else f.art:SetTexCoord(0.08, 0.92, 0.08, 0.92) end
    f.artIcon = view.icon
    f.art:Show(); f.artBorder:Show()
  else
    f.artIcon = nil
    f.art:Hide(); f.artBorder:Hide()
  end
  local c = Toast.ColorOf(view)
  for _, line in ipairs(f.edges) do line:SetColorTexture(c[1], c[2], c[3], 0.9) end
  f.stripe:SetColorTexture(c[1], c[2], c[3], 0.9)
  f.sheen:SetVertexColor(c[1], c[2], c[3])
  f.colorOf = view.group
  setTag(f, view)
  setTitle(f, view, HSQ.Skin:Color(f, "heading"))
  f.body:SetText(tostring(view.line or ""))
  f.lineText = tostring(view.line or "")
  f.body:SetTextColor(HSQ.Skin:Color(f, "text"))
  resetCheer(f, view)
  -- Whisper sits left of Cheer, or in its place when there is no Cheer
  f.whisperShown = view.canWhisper and true or false
  f.whisper:SetShown(f.whisperShown)
  f.whisper:ClearAllPoints()
  if view.canCheer then
    f.whisper:SetPoint("RIGHT", f.cheer, "LEFT", -6, 0)
  else
    f.whisper:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 9)
  end
  -- the words keep clear of the picture on the right; without one they use the room
  local textW = CHEER_W - (16 + PIC + 14) - (hasArt and (ART + 26) or 16)
  f.tag:SetWidth(textW)
  f.title:SetWidth(textW)
  f.body:SetWidth(textW)
  local h = f.body.GetStringHeight and f.body:GetStringHeight()
  local twoLines = type(h) == "number" and h > 16
  local tall = (twoLines or view.canCheer or view.canWhisper) and CHEER_TALL or CHEER_H
  f.tall = tall
  f:SetHeight(tall)
end

---------------------------------------------------------------------------
-- The banner
---------------------------------------------------------------------------
local function makeBanner()
  local f = frameBase("banner")
  f:SetSize(BANNER_W, BANNER_H)
  if HSQ.Skin then HSQ.Skin:MarkDark(f) end

  local top = f:CreateTexture(nil, "BORDER")
  top:SetAtlas(BANNER_TOP)
  top:SetSize(BANNER_W, 112)
  top:SetPoint("TOP")
  local bottom = f:CreateTexture(nil, "BORDER")
  bottom:SetAtlas(BANNER_BOTTOM)
  bottom:SetSize(BANNER_W, 112)
  bottom:SetPoint("BOTTOM")
  local mid = f:CreateTexture(nil, "BACKGROUND")
  mid:SetAtlas(BANNER_MID)
  mid:SetPoint("TOPLEFT", top, "TOPLEFT", 0, -34)
  mid:SetPoint("BOTTOMRIGHT", bottom, "BOTTOMRIGHT", 0, 25)

  local fillTop = f:CreateTexture(nil, "BORDER", nil, 2)
  fillTop:SetAtlas(FILL_TOP)
  fillTop:SetSize(176, 74)
  fillTop:SetPoint("TOP", f, "TOP", 0, 22)
  local fillBottom = f:CreateTexture(nil, "BORDER", nil, 2)
  fillBottom:SetAtlas(FILL_BOTTOM)
  fillBottom:SetSize(66, 28)
  fillBottom:SetPoint("BOTTOM", f, "BOTTOM", 0, 10)
  local fillLeft = f:CreateTexture(nil, "BORDER", nil, 2)
  fillLeft:SetAtlas(FILL_LEFT)
  fillLeft:SetSize(72, 40)
  fillLeft:SetPoint("LEFT", f, "LEFT", 14, -6)
  local fillRight = f:CreateTexture(nil, "BORDER", nil, 2)
  fillRight:SetAtlas(FILL_RIGHT)
  fillRight:SetSize(72, 40)
  fillRight:SetPoint("RIGHT", f, "RIGHT", -14, -6)
  f.plates = { top, bottom, mid, fillTop, fillBottom, fillLeft, fillRight }

  -- the gold glow that swells behind the words and fades
  f.glow = f:CreateTexture(nil, "BACKGROUND", nil, 2)
  f.glow:SetAtlas(GLOW)
  f.glow:SetBlendMode("ADD")
  f.glow:SetSize(380, 140)
  f.glow:SetPoint("CENTER", f, "CENTER", 0, -6)
  f.glow:SetAlpha(0)
  local gg = f.glow:CreateAnimationGroup()
  gg:SetToFinalAlpha(true)
  alpha(gg, 1, 0.3, 0, 1, 0.25)
  scale(gg, 1, 0.9, 0.7, 1.15, "OUT", 0.25)
  alpha(gg, 2, 0.9, 1, 0)
  f.glowGroup = gg

  -- a white flash as it lands
  f.flash = f:CreateTexture(nil, "OVERLAY", nil, 4)
  f.flash:SetAtlas(FLASH)
  f.flash:SetBlendMode("ADD")
  f.flash:SetSize(BANNER_W - 60, 90)
  f.flash:SetPoint("CENTER", f, "CENTER", 0, -6)
  f.flash:SetAlpha(0)
  local fg = f.flash:CreateAnimationGroup()
  fg:SetToFinalAlpha(true)
  alpha(fg, 1, 0.08, 0, 0.6, 0.38)
  alpha(fg, 2, 0.5, 0.6, 0)
  f.flashGroup = fg

  f.pic, f.ring = portrait(f, 40)
  f.pic:SetPoint("TOP", f, "TOP", 0, -26)

  f.tag = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  f.tag:SetPoint("TOP", f.pic, "BOTTOM", 0, -8)
  f.tag:SetWidth(BANNER_W - 150)
  f.tag:SetWordWrap(false)
  f.tag:SetShadowOffset(1, -1)
  f.tag:SetShadowColor(role("shade", 0.9))

  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  local face = HSQ.Skin and HSQ.Skin:TitleFont()
  if type(face) == "string" then f.title:SetFont(face, 26, "") end
  f.title:SetPoint("TOP", f.pic, "BOTTOM", 0, -8)
  f.title:SetWidth(BANNER_W - 150)
  f.title:SetWordWrap(false)
  f.title:SetShadowOffset(1, -1)
  f.title:SetShadowColor(role("shade", 0.9))

  f.body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  f.body:SetPoint("TOP", f.title, "BOTTOM", 0, -6)
  f.body:SetWidth(BANNER_W - 160)
  f.body:SetWordWrap(true)
  if f.body.SetMaxLines then f.body:SetMaxLines(2) end

  f.cheer = cheerButton(f, "crimson")
  f.whisper = whisperButton(f)

  -- coming in: drops from above while it fades in, then settles
  local drop = f:CreateAnimationGroup()
  alpha(drop, 1, 0.2, 0, 1)
  move(drop, 1, 0, 0, 60)
  -- (never by scaling: the game lays the words of a scaled frame out wrongly)
  move(drop, 1, 0.4, 0, -63, "OUT")
  move(drop, 2, 0.14, 0, 3, "IN_OUT")
  f.intro = drop
  f.groups = { drop, gg, fg }
  return f
end

local function fillBanner(f, view)
  setPortrait(f.pic, view)
  local c = Toast.ColorOf(view)
  f.glow:SetVertexColor(c[1], c[2], c[3])
  f.colorOf = view.group
  -- a friend's banner is blue, a guildmate's (and the guild's own) gold
  f.tint = view.who == "friend" and "friend" or "guild"
  local t = Toast.BANNER_TINTS[f.tint]
  for _, plate in ipairs(f.plates) do plate:SetVertexColor(t[1], t[2], t[3]) end
  setTag(f, view)
  -- the name goes under the tag when there is one
  f.title:ClearAllPoints()
  if f.tagText then
    f.title:SetPoint("TOP", f.tag, "BOTTOM", 0, -2)
  else
    f.title:SetPoint("TOP", f.pic, "BOTTOM", 0, -8)
  end
  setTitle(f, view, role("chromeGold"))
  f.body:SetText(tostring(view.line or ""))
  f.lineText = tostring(view.line or "")
  f.body:SetTextColor(role("chromeText"))
  resetCheer(f, view)
  -- Cheer and Whisper side by side in the middle; one alone stands in the middle
  f.whisperShown = view.canWhisper and true or false
  f.whisper:SetShown(f.whisperShown)
  f.cheer:ClearAllPoints()
  f.whisper:ClearAllPoints()
  if view.canCheer and view.canWhisper then
    f.whisper:SetPoint("BOTTOMRIGHT", f, "BOTTOM", -4, 40)
    f.cheer:SetPoint("BOTTOMLEFT", f, "BOTTOM", 4, 40)
  else
    f.cheer:SetPoint("BOTTOM", f, "BOTTOM", 0, 40)
    f.whisper:SetPoint("BOTTOM", f, "BOTTOM", 0, 40)
  end
  f.tall = BANNER_H
end

---------------------------------------------------------------------------
-- Public
---------------------------------------------------------------------------
local function hall() local N = HSQ.Notice; return N ~= nil and N:On() and N or nil end

-- Is the big banner up?
function Toast:BannerUp() return #shown.banner > 0 end

-- The small notice of the new look (UI/Notice.lua): the medal of what happened, the name
-- and the news. Cheer and Whisper come out while the mouse is on it.
local function showSmall(view)
  local M = HSQ.Milestones
  local buttons = {}
  if view.canCheer then
    buttons[1] = { text = L["Cheer"], after = L["Cheered"], stay = true, onClick = function() M:Cheer(view.moment) end }
  end
  if view.canWhisper then buttons[#buttons + 1] = { text = L["Whisper"], stay = true, onClick = view.whisper } end
  local kind = type(view.moment) == "table" and view.moment.kind or view.group
  return HSQ.Notice:Show({ view = view, title = view.title, line = HSQ.Util.Capital(tostring(view.line or "")), class = view.class,
    who = view.who, medal = HSQ.Notice.Medal(kind), icon = view.icon, onClick = view.onClick, buttons = buttons, onGone = view.onGone })
end

-- True when one more notice of that size fits on screen. The banner and the cheers
-- take turns: together they would not fit above the middle of every screen.
function Toast:Room(grand)
  -- (the new look: one pop-up at a time, and news about the player goes first)
  if hall() then return hall():Free() and not (HSQ.Notify and HSQ.Notify:Held() > 0) end
  if grand then return #shown.banner < Toast.MAX_BANNERS and #shown.cheer == 0 end
  return #shown.cheer < Toast.MAX_CHEERS and #shown.banner == 0
end

-- Shows a view from Milestones:View(moment). Returns true.
function Toast:Show(view)
  if type(view) ~= "table" then return false end
  if hall() then
    while #shown.banner > 0 do release(shown.banner[1]) end
    if not view.grand then return showSmall(view) end
    hall():StepAside()
  end
  local kind = view.grand and "banner" or "cheer"
  local list = shown[kind]
  local max = kind == "banner" and Toast.MAX_BANNERS or Toast.MAX_CHEERS
  -- (the core asks Room first; these two only keep the limit and the turns)
  while #list >= max do release(list[1]) end
  local others = shown[kind == "banner" and "cheer" or "banner"]
  while #others > 0 do release(others[1]) end
  local f = table.remove(pools[kind]) or (kind == "banner" and makeBanner() or makeCheer())
  f.view, f.fading, f.hover, f.seen = view, nil, false, nil
  f:SetScript("OnUpdate", nil)
  stopAll(f)
  if kind == "banner" then fillBanner(f, view) else fillCheer(f, view) end
  f:SetAlpha(1)
  f:Show()
  list[#list + 1] = f
  relayout()
  play(f.intro)
  play(f.sheenGroup)
  play(f.glowGroup)
  play(f.flashGroup)
  sound(view)
  schedule(f, kind == "banner" and Toast.BANNER_LIFE or Toast.CHEER_LIFE)
  return true
end

-- The views on screen: the cheers (oldest first), then the banner.
function Toast:Shown()
  local out = {}
  for _, f in ipairs(shown.cheer) do out[#out + 1] = f.view end
  for _, f in ipairs(shown.banner) do out[#out + 1] = f.view end
  local n = HSQ.Notice and HSQ.Notice:Current()
  if n and n.view then out[#out + 1] = n.view end
  return out
end

-- The frame showing a view (for tests and for code that wants to point at it).
function Toast:FrameOf(view)
  for _, list in pairs(shown) do
    for _, f in ipairs(list) do if f.view == view then return f end end
  end
  return nil
end

-- A fight starts: the notices on screen fade away now, so nothing stays over
-- the fight. They count as not seen, so the recent moments box has them after it.
-- Returns how many.
function Toast:FadeAll()
  local n = 0
  if hall() then hall():StepAside() end
  for _, list in pairs(shown) do
    for _, f in ipairs(list) do
      startFade(f)
      n = n + 1
    end
  end
  return n
end

function Toast:DismissAll()
  local all = {}
  for _, list in pairs(shown) do for _, f in ipairs(list) do all[#all + 1] = f end end
  for _, f in ipairs(all) do release(f) end
end
