-- The window of Hearthsquare Loot: the painting of the raid with the way from boss to boss
-- over it, one page at a time below, and the row of pages at the foot. The pages are in the
-- files after this one (Page*.lua); each says here how it is built and filled.
local _, HSQ = ...
local Win = HSQ:NewModule("LootWindow")
local F, K, L, Util, RL, Settings = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util, HSQ.RaidLoot, HSQ.Settings
local Atlas = HSQ.Atlas

local W, H, BAR = 940, 620, 46
Win.W, Win.H = W, H
Win.HIGH, Win.FLAT = 205, 120 -- how far the painting reaches down: with the way through the raid, and without

Settings:Define({
  key = "lootWindowOpen", category = "loot", default = true,
  label = "Open once when I hand out the loot",
  help = "Opens the Hearthsquare Loot window one time when loot is set up and you are the loot master. Never in a fight, and for nobody else.",
})
Settings:Define({
  key = "lootWindowSize", category = "loot", type = "range", default = 100, min = 60, max = 130, step = 5,
  label = "Size of the loot window", help = "How big the Hearthsquare Loot window is, in percent.",
  onChange = function() if Win.frame then Win:Place() end end,
})

local PAGES, ORDER = {}, {}
local NAV = { { "tonight", "dice", L["Tonight"] }, { "reserves", "tag", L["Reserves"] }, { "council", "gavel", L["Council"] }, { "standings", "scales", L["Standings"] },
  { "rules", "list", L["Rules"] }, { "log", "chart", L["Loot log"] }, { "atlas", "swords", L["Loot Atlas"] }, { "options", "circle", L["Options"] } }
Win.NAV = NAV

-- page: { build(p), refresh(p), events = {}, tick(p), way = true (the painting is high, with the bosses) }
function Win:Page(key, page) page.key = key; PAGES[key] = page; ORDER[#ORDER + 1] = key end

local function saved()
  local char = HSQ.DB.char
  if type(char.lootWindow) ~= "table" then char.lootWindow = {} end
  return char.lootWindow
end
Win.Saved = saved

---------------------------------------------------------------------------
-- The way through the raid
---------------------------------------------------------------------------
local YS = { 96, 128, 90, 122, 92, 128, 90, 120 }
local MOST = 8 -- bosses on the way at one time
local function buildWay(f)
  local way = CreateFrame("Frame", nil, f)
  way:SetPoint("TOPLEFT"); way:SetSize(W, Win.HIGH)
  way.nodes, way.links, way.from = {}, {}, 0
  local function step(n, text) local b = K.IconButton(way, "right", 14, function() way.from = way.from + n; way:Draw() end, text); if n < 0 then b.icon:SetRotation(math.pi) end return b end
  way.back = step(-MOST + 1, L["Earlier bosses"]); way.back:SetPoint("TOPLEFT", 4, -98)
  way.on = step(MOST - 1, L["Later bosses"]); way.on:SetPoint("TOPRIGHT", -4, -98)

  local function node(i)
    local b = way.nodes[i]
    if b then return b end
    b = CreateFrame("Button", nil, way)
    b:SetFrameLevel((way:GetFrameLevel() or 1) + 2)
    b.glow = b:CreateTexture(nil, "BACKGROUND", nil, -2); b.glow:SetTexture(F.OWN .. "Raid\\glow"); b.glow:SetPoint("CENTER")
    b.fill = b:CreateTexture(nil, "BACKGROUND", nil, 1); b.fill:SetTexture(F.OWN .. "Loot\\disc"); b.fill:SetAllPoints()
    b.ring = b:CreateTexture(nil, "BORDER", nil, 1); b.ring:SetTexture(F.OWN .. "Loot\\mid"); b.ring:SetAllPoints()
    b.sign = F.Sign(b, "check", 16, "ffe9a8"); b.sign:SetPoint("CENTER")
    b.num = F.Text(b, 15, "dfe8df", "CENTER"); b.num:SetPoint("CENTER")
    b.name = F.Shade(F.Text(b, 12.5, "text", "CENTER", true)); b.name:SetWordWrap(true); b.name:SetPoint("TOP", b, "BOTTOM", 0, -4)
    if b.name.SetMaxLines then b.name:SetMaxLines(2) end
    b:SetScript("OnClick", function(self) if way.pick and self.data then way.pick(self.data) end end)
    b:SetScript("OnEnter", function(self) self.ring:SetVertexColor(F.Rgb("light")) end) -- fixed color: this window's palette
    b:SetScript("OnLeave", function(self) self.ring:SetVertexColor(F.Rgb(self.edge or "gold")) end) -- fixed color: this window's palette
    way.nodes[i] = b
    return b
  end
  -- between two bosses: a dark line under, and gold (done) or dots (still to come) on it
  local function link(i)
    local l = way.links[i]
    if l then return l end
    l = { dark = way:CreateLine(nil, "BACKGROUND", nil, 2), gold = way:CreateLine(nil, "BACKGROUND", nil, 3), dots = {} }
    l.dark:SetColorTexture(0, 0, 0, 0.65); l.dark:SetThickness(9) -- fixed color: a shadow
    l.gold:SetColorTexture(F.Rgb("gold")); l.gold:SetThickness(4) -- fixed color: this window's palette
    way.links[i] = l
    return l
  end
  local function connect(l, x1, y1, x2, y2, done)
    for _, t in ipairs({ l.dark, l.gold }) do t:SetStartPoint("TOPLEFT", way, x1, -y1); t:SetEndPoint("TOPLEFT", way, x2, -y2) end
    l.dark:Show(); l.gold:SetShown(done)
    local n = done and 0 or math.floor(math.sqrt((x2 - x1) ^ 2 + (y2 - y1) ^ 2) / 11)
    for k = 1, math.max(n, #l.dots) do
      local d = l.dots[k]
      if k <= n and not d then
        d = way:CreateTexture(nil, "BACKGROUND", nil, 4); d:SetTexture(F.OWN .. "Loot\\disc"); d:SetSize(4, 4); d:SetVertexColor(F.Rgb("b9c7b9")) -- fixed color: this window's palette
        l.dots[k] = d
      end
      if d then
        d:SetShown(k <= n)
        if k <= n then d:ClearAllPoints(); d:SetPoint("CENTER", way, "TOPLEFT", x1 + (x2 - x1) * (k - 0.5) / n, -(y1 + (y2 - y1) * (k - 0.5) / n)) end
      end
    end
  end

  -- list: { { name, label, state = "done" | "now" | "next", n } }; pick(boss): a click on one.
  -- words: the sign of "now" is its number (the reserves), not the swords
  function way:Put(list, pick, words)
    self.list, self.pick, self.words = list, pick, words
    local key = #list .. (list[1] and list[1].name or "")
    if key ~= self.key then self.key, self.from, self.was = key, 0, nil end
    for i, b in ipairs(list) do
      if b.state == "now" and self.was ~= b.name then
        self.was = b.name
        if i <= self.from or i > self.from + MOST then self.from = i - 4 end
      end
    end
    self:Draw()
  end
  function way:Draw()
    local list = self.list or {}
    local n = math.min(#list, MOST)
    self.from = math.max(0, math.min(self.from, #list - n))
    self.back:SetShown(self.from > 0); self.on:SetShown(self.from + n < #list)
    local wide = n > 1 and math.min(150, 812 / (n - 1)) or 0
    local x0 = W / 2 - wide * (n - 1) / 2
    local px, py, pdone
    for i = 1, math.max(n, #self.nodes) do
      local d = i <= n and list[i + self.from] or nil
      local b = d and node(i) or self.nodes[i]
      if b then b:SetShown(d ~= nil) end
      if d then
        local x, y = x0 + wide * (i - 1), YS[(i - 1) % #YS + 1]
        local now, done = d.state == "now", d.state == "done"
        local z = now and 52 or 36
        b.data, b.edge = d, (now or done) and "gold" or "7d8c7f"
        b:SetSize(z, z); b:ClearAllPoints(); b:SetPoint("CENTER", way, "TOPLEFT", x, -y)
        b.glow:SetSize(z * 2.1, z * 2.1); b.glow:SetVertexColor(F.Rgb(now and "hot" or "black")); b.glow:SetAlpha(now and 0.9 or 0.8) -- fixed color: this window's palette
        b.fill:SetVertexColor(F.Rgb(done and "6d5313" or now and "gold" or "1a231d")) -- fixed color: this window's palette
        b.ring:SetVertexColor(F.Rgb(b.edge)) -- fixed color: this window's palette
        local sign = done or now and not self.words
        b.sign:SetShown(sign)
        if sign then b.sign:Sign(done and "check" or "swords"); b.sign:SetSize(done and 17 or 27, done and 17 or 27); b.sign:Tone(done and "ffe9a8" or "dark") end
        b.num:SetShown(not sign); b.num:SetText(tostring(d.n or i + self.from)); b.num:Tone(now and "dark" or "dfe8df")
        b.name:SetWidth(math.max(90, math.min(wide > 0 and wide + 2 or 220, 150))); b.name:SetText(d.label or d.name); b.name:Tone(now and "light" or done and "white" or "c3d0c3")
        if i > 1 then connect(link(i - 1), px, py, x, y, pdone and (done or now)) end
        px, py, pdone = x, y, done
      end
    end
    for i = math.max(n, 1), #self.links do
      local l = self.links[i]
      l.dark:Hide(); l.gold:Hide()
      for _, t in ipairs(l.dots) do t:Hide() end
    end
  end
  return way
end

---------------------------------------------------------------------------
-- Which raid, and which of its bosses are done
---------------------------------------------------------------------------
-- The raid the window speaks of: the one the loot runs in, the one I am in, the one looked
-- up last, else the first the Atlas has. Returns the Atlas's place or nil.
function Win:Raid()
  local run = RL.run
  local inst = run and run.zone and Atlas:Instance(run.zone)
  if inst and inst.raid then return inst end
  local here, raid = Atlas:Current()
  inst = raid and Atlas:Instance(here)
  if inst then return inst end
  inst = saved().place and Atlas:Instance(saved().place)
  if inst then return inst end
  return Atlas:Instances("raid")[1] or Atlas:Instances()[1]
end

-- The bosses of a place for the way. mode nil: how far the raid is tonight.
function Win:Bosses(inst, chosen, count)
  local out = {}
  local done, last = {}, nil
  if not chosen and not count then
    local raid = HSQ.Raids and HSQ.Raids:Current()
    for _, b in ipairs(raid and raid.bosses or {}) do if type(b.name) == "string" then done[b.name] = true; last = b.name end end
    for _, d in ipairs(RL.run and RL:Drops() or {}) do if d.boss then done[d.boss] = true end end
    local drops = RL.run and RL:Drops() or {}
    if #drops > 0 and drops[#drops].boss then last = drops[#drops].boss end
  end
  for _, b in ipairs(HSQ.LootBosses.Of(inst)) do
    if b.name ~= Atlas.OTHER and not b.unlisted then
      local label = b.label or b.name
      local state = "next"
      if chosen then state = chosen == b.name and "now" or "next"
      elseif last == b.name or last == label then state = "now"
      elseif done[b.name] or done[label] then state = "done" end
      out[#out + 1] = { name = b.name, label = label, state = state, n = count and count(b) or nil }
    end
  end
  return out
end

function Win:Painting(inst, zone)
  local media = HSQ.MediaData
  if not (media and media.places) then return nil end
  local file = inst and inst.map and media.places[inst.map]
  local name = zone or inst and inst.name
  file = file or name and media.placeNames and media.placeNames[Atlas.PlaceKey(name) or ""]
  return media.root .. (file or "Places\\loot-lists")
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
function Win:Place()
  local f = self.frame
  local p = (HSQ.DB.char.blackPlaces or {}).LootWindow
  f:SetScale((tonumber(Settings:Get("lootWindowSize")) or 100) / 100)
  f:ClearAllPoints()
  if not (type(p) == "table" and pcall(f.SetPoint, f, p[1], UIParent, p[2], p[3], p[4])) then
    f:ClearAllPoints(); f:SetPoint("CENTER", 0, 20)
  end
end

local function build()
  local f = CreateFrame("Frame", "HearthsquareLootWindow", UIParent)
  f:SetSize(W, H)
  f.tab = "rules" -- (to the black windows: a page they do not open over when a roll ends; Join.lua)
  HSQ.Widgets.Stack(f)
  f:EnableMouse(true)
  F.Glow(f, "black", 0.95, 14)
  F.Shape(f, "disc", 5, "BACKGROUND", -4):Paint("base")
  -- the painting, darker to the top and gone at its foot
  local strip = CreateFrame("Frame", nil, f); strip:SetPoint("TOPLEFT", 1, -1); strip:SetPoint("TOPRIGHT", -1, -1)
  strip.art = strip:CreateTexture(nil, "BACKGROUND", nil, -3); strip.art:SetAllPoints()
  strip.up = strip:CreateTexture(nil, "BACKGROUND", nil, -2); strip.up:SetPoint("TOPLEFT"); strip.up:SetPoint("TOPRIGHT")
  strip.low = strip:CreateTexture(nil, "BACKGROUND", nil, -2); strip.low:SetPoint("TOPLEFT", strip.up, "BOTTOMLEFT"); strip.low:SetPoint("BOTTOMRIGHT")
  F.Blend(strip.up, "VERTICAL", "base", 0.13, "base", 0.6); F.Blend(strip.low, "VERTICAL", "base", 1, "base", 0.13)
  f.strip = strip
  function strip:Put(path, high)
    self:SetHeight(high); self.up:SetHeight(high * 0.45)
    self.art:SetShown(path ~= nil)
    if path then HSQ.Skin:FitPlate(self.art, path, W - 2, high); self.art:SetVertexColor(0.62, 0.62, 0.62) end -- fixed color: the painting, darker
  end
  local edge = CreateFrame("Frame", nil, f); edge:SetAllPoints(); edge:SetFrameLevel((f:GetFrameLevel() or 1) + 1)
  F.Shape(edge, "mid", 5, "BORDER", 4):Paint("edge")
  f.way = buildWay(f)

  -- the top line: what, a few words, and the page's buttons
  local head = CreateFrame("Frame", nil, f); head:SetPoint("TOPLEFT"); head:SetPoint("TOPRIGHT"); head:SetHeight(50)
  head:SetFrameLevel((f:GetFrameLevel() or 1) + 4)
  f.head = head
  f.title = F.Shade(F.Text(head, 22, "text", "LEFT", true)); f.title:SetPoint("LEFT", 22, -4)
  f.sub = F.Shade(F.Text(head, 14, "soft")); f.sub:SetPoint("LEFT", f.title, "RIGHT", 14, -2)
  local x = K.IconButton(head, "close", 14, function() f:Hide() end, L["Close"]); x:SetPoint("RIGHT", -12, -4)
  f.x = x
  K.Movable(f, head, "LootWindow")

  -- the pages at the foot
  local bar = CreateFrame("Frame", nil, f); bar:SetPoint("BOTTOMLEFT", 1, 1); bar:SetPoint("BOTTOMRIGHT", -1, 1); bar:SetHeight(BAR)
  F.Fill(bar, "bar", "BACKGROUND", 1):SetAllPoints()
  local line = F.Line(bar); line:SetPoint("TOPLEFT"); line:SetPoint("TOPRIGHT")
  bar.tabs = {}
  for i, n in ipairs(NAV) do
    local b = CreateFrame("Button", nil, bar)
    b:SetHeight(BAR)
    b.sign = F.Sign(b, n[2], 17, "dim"); b.sign:SetPoint("LEFT")
    b.label = F.Text(b, 15, "dim"); b.label:SetPoint("LEFT", 24, 0); b.label:SetText(n[3])
    b.mark = F.Fill(b, "gold", "ARTWORK", 3); b.mark:SetHeight(2); b.mark:SetPoint("TOPLEFT"); b.mark:SetPoint("TOPRIGHT")
    b.dot = F.Sign(b, "dot", 7, "hot"); b.dot:SetPoint("TOPLEFT", 13, -12); b.dot:Hide()
    b.key = n[1]
    function b:Paint(over)
      local on = Win.at == self.key
      self.sign:Tone(on and "gold" or over and "text" or "dim"); self.label:Tone(on and "light" or over and "text" or "dim"); self.mark:SetShown(on)
    end
    b:SetScript("OnEnter", function(self) self:Paint(true) end)
    b:SetScript("OnLeave", function(self) self:Paint(false) end)
    b:SetScript("OnClick", function(self) Win:Open(self.key) end)
    bar.tabs[i] = b
  end
  -- the words share the line: long languages get smaller letters before they touch
  function bar:Lay()
    for _, size in ipairs({ 15, 14, 13, 12, 11 }) do
      local wide = 0
      for _, b in ipairs(self.tabs) do
        b.label:SetFont(K.FontFile(), size, "")
        b:SetWidth(26 + math.ceil(b.label:GetStringWidth() or 50)); wide = wide + b:GetWidth()
      end
      local gap = (W - 44 - wide) / (#self.tabs - 1)
      if gap >= 14 or size == 11 then
        local at = 22
        for _, b in ipairs(self.tabs) do b:ClearAllPoints(); b:SetPoint("LEFT", at, 0); at = at + b:GetWidth() + gap end
        return
      end
    end
  end
  bar:Lay()
  f.bar = bar

  f.pages = {}
  local wait = 0
  f:SetScript("OnUpdate", function(_, dt)
    wait = wait + (dt or 0)
    if wait < 0.2 then return end
    wait = 0
    local p = f.pages[Win.at]
    if p and p.def.tick then HSQ.SafeCall(p.def.tick, p) end
  end)
  -- (the small bar stays away while the window is up, also when a trade brought it back)
  f:SetScript("OnShow", function() HSQ.RaidLootWindows:UpdateBar() end)
  f:SetScript("OnHide", function() K.CloseMenu(); HSQ.RaidLootWindows:UpdateBar() end)
  if type(_G.UISpecialFrames) == "table" then table.insert(_G.UISpecialFrames, "HearthsquareLootWindow") end
  f:Hide()
  return f
end

-- The page's words and buttons on the top line. buttons: frames of the page, the first one
-- at the right edge. Returns nothing; called by every page's refresh.
function Win:Head(title, sub, buttons)
  local f = self.frame
  f.title:SetText(title or ""); f.sub:SetText(sub or "")
  local x = F.Row(buttons or {}, f.head, "RIGHT", 46, -4)
  f.sub:ClearAllPoints(); f.sub:SetPoint("LEFT", f.title, "RIGHT", 14, -2); f.sub:SetPoint("RIGHT", f.head, "RIGHT", -x - 4, -6)
end
-- The painting, and the way with its bosses (nil: none).
function Win:Scene(path, bosses, pick, words)
  local f = self.frame
  f.strip:Put(path, bosses and self.HIGH or self.FLAT)
  f.way:SetShown(bosses ~= nil)
  if bosses then f.way:Put(bosses, pick, words) end
end

local function page(key)
  local f = Win.frame
  local p = f.pages[key]
  if p then return p end
  local def = PAGES[key]
  p = CreateFrame("Frame", nil, f)
  p:SetPoint("TOPLEFT"); p:SetPoint("BOTTOMRIGHT", 0, BAR)
  p:SetFrameLevel((f:GetFrameLevel() or 1) + 5)
  p.def, p.key = def, key
  f.pages[key] = p
  p:Hide()
  def.build(p)
  local waiting = false
  function p:Refresh() if self:IsShown() then HSQ.SafeCall(def.refresh, self) end end
  function p:Later()
    if waiting or not f:IsShown() or Win.at ~= key then return end
    waiting = true
    C_Timer.After(0, function() waiting = false; if f:IsShown() and Win.at == key then p:Refresh() end end)
  end
  for _, e in ipairs(def.events or {}) do HSQ:On(e, function() p:Later() end) end
  return p
end

local ALIAS = { home = "tonight", loot = "tonight", raid = "tonight", settings = "options", history = "log", warmarks = "standings", charter = "rules", browse = "atlas", sr = "reserves" }
-- key: a page (nil: the last one); opts: what it should show (see each page)
function Win:Open(key, opts)
  key = ALIAS[key] or key or saved().page
  if not PAGES[key] then key = "tonight" end
  self.frame = self.frame or build()
  local f = self.frame
  if not f:IsShown() then self:Place() end
  K.CloseMenu()
  -- (never two loot windows over each other)
  local black = self.BlackPage and self:BlackPage()
  if black then black:Hide() end
  if self.text then self.text:Hide() end
  self.at = key
  if key ~= "options" then saved().page = key end
  local p = page(key)
  p.opts = opts
  for k, o in pairs(f.pages) do o:SetShown(k == key) end
  for _, b in ipairs(f.bar.tabs) do b:Paint(false) end
  f:Show()
  p:Refresh()
  self:Marks()
  HSQ.RaidLootWindows:UpdateBar()
  return true
end
function Win:Shown(key) return self.frame ~= nil and self.frame:IsShown() and (key == nil or self.at == key) end
function Win:Close() if self.frame then self.frame:Hide() end end
function Win:Toggle() if self:Shown() then self:Close() else self:Open() end end
function Win:Refresh() if self:Shown() then self.frame.pages[self.at]:Refresh() end end

-- A gold dot at the pages where something waits for me.
function Win:Marks()
  if not self:Shown() then return end
  local hot = {}
  for _, d in ipairs(RL:Active() and RL:Drops() or {}) do if d.state == "check" or d.state == "won" then hot.tonight = true end end
  local item = HSQ.RaidLootCouncil:Current()
  if item and not item.awarded and RL:OnCouncil() and not item.myVote then hot.council = true end
  local v = HSQ.Reserves:View()
  if v and not v.locked and #v.my < v.per then hot.reserves = true end
  for _, b in ipairs(self.frame.bar.tabs) do b.dot:SetShown(hot[b.key] == true and self.at ~= b.key) end
end

-- Did it work? If not, its reason stands over the page for a few seconds.
function Win:Say(ok, why)
  if ok or not why then return ok end
  local f = self.frame
  if not f then HSQ:Print(why) return ok end
  if not f.note then
    f.note = CreateFrame("Frame", nil, f); f.note:SetFrameLevel((f:GetFrameLevel() or 1) + 30)
    f.note:SetPoint("BOTTOM", 0, BAR + 10); f.note:SetHeight(32)
    F.Shape(f.note, "disc", 16, "BACKGROUND", 1, true):Paint("2a130d"); F.Shape(f.note, "thin", 16, "BORDER", 1, true):Paint("bad")
    f.note.text = F.Text(f.note, 14, "text", "CENTER"); f.note.text:SetPoint("CENTER")
  end
  f.note.text:SetText(why)
  f.note:SetWidth(math.min(W - 60, math.ceil(f.note.text:GetStringWidth() or 200) + 40)); f.note:Show()
  f.noteId = (f.noteId or 0) + 1
  local id = f.noteId
  C_Timer.After(6, function() if f.noteId == id then f.note:Hide() end end)
  return ok
end

function Win:OnEnable()
  for _, e in ipairs({ "RAID_LOOT_CHANGED", "LOOT_SESSION_CHANGED", "RESERVES_CHANGED" }) do HSQ:On(e, Util.Throttle(function() Win:Marks() end, 0.2)) end
end
