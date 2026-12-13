-- One chat view for every chat tab (guild, officer, family): a dark chat panel
-- with lines (time, rank mark, name in class color, the message in the
-- channel's color), item links that work, text size buttons, a name menu, day
-- lines, a "new since you last looked" line, search, and a pop-out window.
-- The lines are shown by the game's own ScrollingMessageFrame (hyperlinks on,
-- fading off). The pieces that decide what a line says are plain functions
-- (ChatView.BuildLines, ChatView.Format, ...) so the tests can reach them.
local _, HSQ = ...
local CV = HSQ:NewModule("ChatView")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

---------------------------------------------------------------------------
-- Channels: where the lines come from and how they look
---------------------------------------------------------------------------
-- Chat colors are meaningful colors on a panel that stays black in every theme.
CV.CHANNELS = {
  GUILD = { label = "Guild chat", hkey = "guild", event = "CHAT_ADDED",
    color = { 0.25, 1.0, 0.25 } }, -- fixed color: the game's guild chat green
  OFFICER = { label = "Officer chat", hkey = "officer", event = "CHAT_ADDED",
    color = { 0.25, 0.75, 0.25 } }, -- fixed color: the game's officer chat green
  FAMILY = { label = "Family chat", hkey = "family", event = "FAMILY_CHAT",
    color = { 1.0, 0.78, 0.40 } }, -- fixed color: warm gold, family chat's own color on black
  COMMUNITY = { label = "Communities", hkey = "communities",
    color = { 0.55, 0.75, 1.0 } }, -- fixed color: soft blue, for a community chat on black
}

local TIME_HEX = "|cff8c8c8c" -- fixed color: dim grey of the time on the black chat panel
local NAME_HEX = "|cffcccccc" -- fixed color: light grey for a name whose class is not known
local GUILD_HEX = "|cff9a9a9a" -- fixed color: grey of the guild after a family chat name
local NOTE_COLOR = { 0.62, 0.62, 0.62 } -- fixed color: grey of the day lines on the black chat panel
local NEW_COLOR = { 1.0, 0.82, 0.0 } -- fixed color: the game's gold for the "new since you last looked" line
local STAR_TEXT = "|cffffd100*|r " -- fixed color: gold star mark when the painted look is off
local CROWN_GAME = "Interface\\GroupFrame\\UI-Group-LeaderIcon"
local RULE = "|TInterface\\Buttons\\WHITE8X8:1:56:0:0:8:8:0:8:0:8:110:110:110|t" -- fixed color: thin grey rule beside a day line

-- Where each channel's lines come from, what it sends, and what an empty one says.
local function chat() return HSQ.Chat end
local function families() return HSQ.Families end
CV.SOURCES = {
  GUILD = {
    messages = function(filter) local C = chat(); return C and C:Messages("GUILD", filter) or {} end,
    lastRead = function() local C = chat(); return C and C:LastRead("GUILD") or 0 end,
    markRead = function() local C = chat(); if C then C:MarkRead("GUILD") end end,
    send = function(text) local C = chat(); if C then C:Send("GUILD", text) end end,
    canSend = function() return true end,
    placeholder = function() return L["Message the guild..."] end,
    empty = function() return L["No messages yet. They're saved from now on."] end,
    matches = function(ch) return ch == "GUILD" end,
  },
  OFFICER = {
    messages = function(filter) local C = chat(); return C and C:Messages("OFFICER", filter) or {} end,
    lastRead = function() local C = chat(); return C and C:LastRead("OFFICER") or 0 end,
    markRead = function() local C = chat(); if C then C:MarkRead("OFFICER") end end,
    send = function(text) local C = chat(); if C then C:Send("OFFICER", text) end end,
    canSend = function() return true end,
    placeholder = function() return L["Message the officers..."] end,
    empty = function() return L["No messages yet. They're saved from now on."] end,
    matches = function(ch) return ch == "OFFICER" end,
    allowed = function() local C = chat(); return C ~= nil and C:CanReadOfficer() end,
  },
  FAMILY = {
    messages = function(filter)
      local F = families()
      local list = F and F.messages or {}
      if not filter or filter == "" then return list end
      local f, out = filter:lower(), {}
      local plain = HSQ.Chat and HSQ.Chat.Plain or function(t) return t end
      for _, m in ipairs(list) do
        if type(m.m) == "string" and type(m.n) == "string"
          and (plain(m.m):lower():find(f, 1, true) or m.n:lower():find(f, 1, true)) then out[#out + 1] = m end
      end
      return out
    end,
    send = function(text) local F = families(); if F then F:Say(text) end end,
    canSend = function() local F = families(); return F ~= nil and F:Config() ~= nil end,
    placeholder = function() return L["Message the family..."] end,
    empty = function()
      local F = families()
      return (F and F:Config()) and L["Family chat: messages from all guilds in your family."]
        or L["Your guild isn't in a guild family. The Guild Master can set one up in the Town Hall."]
    end,
    matches = function() return true end,
    allowed = function() return families() ~= nil end,
  },
}

---------------------------------------------------------------------------
-- Text size: five steps, remembered for the whole account
---------------------------------------------------------------------------
CV.SIZES = { 12, 14, 16, 18, 20 }
CV.DEFAULT_SIZE = 14

local function sizeIndex(size)
  for i, s in ipairs(CV.SIZES) do if s == size then return i end end
  return nil
end

function CV.Size()
  local acc = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  local s = acc and acc.chatSize
  if type(s) == "number" and sizeIndex(s) then return s end
  return CV.DEFAULT_SIZE
end

local chatFont
local function fontFile()
  local f = _G.ChatFontNormal
  if f and type(f.GetFont) == "function" then
    local ok, file = pcall(f.GetFont, f)
    if ok and type(file) == "string" and file ~= "" then return file end
  end
  return _G.STANDARD_TEXT_FONT or "Fonts\\FRIZQT__.TTF"
end
-- The font every chat view uses (one object, so a new size reaches all at once).
function CV.Font()
  if not chatFont and type(_G.CreateFont) == "function" then
    chatFont = _G.CreateFont("HSQChatFont")
    if chatFont and chatFont.SetShadowOffset then
      chatFont:SetShadowOffset(1, -1)
      chatFont:SetShadowColor(HSQ.Skin:Role("shade", 1))
      chatFont:SetJustifyH("LEFT")
      if chatFont.SetIndentedWordWrap then chatFont:SetIndentedWordWrap(true) end
    end
  end
  if chatFont and chatFont.SetFont then chatFont:SetFont(fontFile(), CV.Size(), "") end
  return chatFont
end

CV.views = {}

-- Step the size up (+1) or down (-1). Returns the new size.
function CV.StepSize(delta)
  local i = sizeIndex(CV.Size()) or 2
  local n = math.max(1, math.min(#CV.SIZES, i + (delta or 0)))
  local acc = HSQ.DB and HSQ.DB.Account and HSQ.DB:Account()
  if acc then acc.chatSize = CV.SIZES[n] end
  CV.Font()
  for _, v in ipairs(CV.views) do v:ApplySize() end
  return CV.SIZES[n]
end

---------------------------------------------------------------------------
-- What a line says
---------------------------------------------------------------------------
local function plain(text)
  local C = HSQ.Chat
  if C and C.Plain then return C.Plain(text) end
  return type(text) == "string" and text or ""
end

-- Is `word` in `hay` as a whole word (not inside a longer one)?
local function hasWord(hay, word)
  if type(word) ~= "string" or word == "" then return false end
  local from = 1
  while true do
    local s, e = hay:find(word, from, true)
    if not s then return false end
    local before = s > 1 and hay:sub(s - 1, s - 1) or ""
    local after = hay:sub(e + 1, e + 1)
    if not before:find("[%w\128-\255]") and not after:find("[%w\128-\255]") then return true end
    from = s + 1
  end
end

-- Does this message say my first name or my full name?
function CV.Mentions(text, me)
  if type(text) ~= "string" or Util.IsSecret(text) or type(me) ~= "string" or me == "" then return false end
  local hay = plain(text):lower()
  if hasWord(hay, me:lower()) then return true end
  local first = Util.FirstName(me)
  return first ~= nil and first ~= me and hasWord(hay, first:lower())
end

-- "gm" (rank 0), "officer" (a rank that holds a right beyond the plain member
-- ones: the addon's officer rule) or nil.
function CV.RankKind(rank, cache)
  if type(rank) ~= "number" then return nil end
  if rank == 0 then return "gm" end
  if cache and cache[rank] ~= nil then return cache[rank] or nil end
  local P, kind = HSQ.Permissions, false
  if P and P.RIGHTS then
    for _, right in ipairs(P.RIGHTS) do
      if right.id ~= "rights.edit" and P:RankHas(rank, right.id) then kind = "officer"; break end
    end
  end
  if cache then cache[rank] = kind end
  return kind or nil
end

-- The mark before a name: a crown for the Guild Master, a star for officers.
-- The painted icons in the Hearthsquare look, the game's crown and a gold star otherwise.
function CV.Mark(kind, painted)
  if kind ~= "gm" and kind ~= "officer" then return "" end
  local Skin = HSQ.Skin
  if painted ~= false and Skin and Skin:Enabled() then
    local p = Skin:IconPath(kind == "gm" and "crown" or "star")
    if p then return "|T" .. p .. ":0|t " end
  end
  if kind == "gm" then return "|T" .. CROWN_GAME .. ":0|t " end
  return STAR_TEXT
end

function CV.ClassHex(class)
  local c = _G.RAID_CLASS_COLORS and type(class) == "string" and _G.RAID_CLASS_COLORS[class]
  if type(c) == "table" and type(c.r) == "number" then
    return string.format("|cff%02x%02x%02x", math.floor(c.r * 255 + 0.5), math.floor(c.g * 255 + 0.5), math.floor(c.b * 255 + 0.5))
  end
  return NAME_HEX
end

local function dayKey(t) return date("%Y-%m-%d", t) end

function CV.DayLabel(t, now)
  now = now or Util.Now()
  local k = dayKey(t)
  if k == dayKey(now) then return L["Today"] end
  if k == dayKey(now - 86400) then return L["Yesterday"] end
  return date("%a %d %b %Y", t)
end

local function lookup(name)
  local M = HSQ.Members
  if not M or type(name) ~= "string" then return nil end
  return (M.byName and M.byName[name]) or (M.Get and M:Get(name)) or nil
end

-- Lines for messages (oldest first). ctx = { color, lastRead, now, me, prevDay,
-- newDone, painted }. Returns the entries and ctx (prevDay and newDone carried on,
-- so later messages can be added to the end). Each entry:
--   { kind = "day" | "new", label, r, g, b }
--   { kind = "msg", time, mark, name, nameHex, guild, text, r, g, b, mention, t }
function CV.BuildLines(msgs, ctx)
  ctx = ctx or {}
  local out, color, ranks = {}, ctx.color or CV.CHANNELS.GUILD.color, {}
  local now = ctx.now or Util.Now()
  for _, m in ipairs(msgs or {}) do
    if type(m) == "table" and type(m.t) == "number" and type(m.m) == "string" then
      local day = dayKey(m.t)
      if day ~= ctx.prevDay then
        out[#out + 1] = { kind = "day", label = CV.DayLabel(m.t, now), r = NOTE_COLOR[1], g = NOTE_COLOR[2], b = NOTE_COLOR[3] }
        ctx.prevDay = day
      end
      if not ctx.newDone and type(ctx.lastRead) == "number" and ctx.lastRead > 0 and m.t > ctx.lastRead then
        out[#out + 1] = { kind = "new", label = L["New since you last looked"], r = NEW_COLOR[1], g = NEW_COLOR[2], b = NEW_COLOR[3] }
        ctx.newDone = true
      end
      local name = type(m.n) == "string" and m.n ~= "" and m.n ~= "?" and m.n or nil
      local member = name and lookup(name)
      local own = name ~= nil and name == ctx.me
      out[#out + 1] = {
        kind = "msg", t = m.t, time = date("%H:%M", m.t), text = m.m,
        name = name or "?", link = name ~= nil,
        nameHex = CV.ClassHex(member and member.class),
        mark = CV.Mark(member and CV.RankKind(member.rank, ranks), ctx.painted),
        guild = type(m.g) == "string" and m.g ~= "" and m.g:gsub("|", "") or nil,
        r = color[1], g = color[2], b = color[3],
        mention = not own and CV.Mentions(m.m, ctx.me) or false,
      }
    end
  end
  return out, ctx
end

-- The text of one entry as the chat panel shows it. id goes into the name's link.
function CV.Format(e, id)
  if e.kind == "day" or e.kind == "new" then return RULE .. "  " .. e.label .. "  " .. RULE end
  local name = e.link and ("|Hhsqchat:" .. tostring(id) .. "|h" .. e.nameHex .. e.name .. "|r|h") or (e.nameHex .. e.name .. "|r")
  local guild = e.guild and (" " .. GUILD_HEX .. "<" .. e.guild .. ">|r") or ""
  return TIME_HEX .. e.time .. "|r  " .. (e.mark or "") .. name .. guild .. ": " .. e.text
end

---------------------------------------------------------------------------
-- The name menu: Whisper, Invite, Member card
---------------------------------------------------------------------------
local function canInvite()
  local P = _G.C_PartyInfo
  if type(P) == "table" and type(P.CanInvite) == "function" then
    local ok, v = pcall(P.CanInvite)
    if ok and not Util.IsSecret(v) then return v and true or false end
  end
  return true
end

function CV.MenuOptions(name)
  local M = HSQ.Members
  local me = M and M.me
  local member = lookup(name)
  local opts = {}
  if name ~= me then
    opts[#opts + 1] = { value = "whisper", label = "Whisper" }
    if canInvite() and not (member and member.mobile) then opts[#opts + 1] = { value = "invite", label = "Invite" } end
  end
  if member then opts[#opts + 1] = { value = "card", label = "Member card" } end
  -- the lines every player menu ends with: my book, Copy name, my blacklist, Ignore
  if W.NameMenuExtras then W.NameMenuExtras(name, opts) end
  return opts
end

-- Do one of the menu's actions for a full name (never split).
function CV.Act(action, name)
  if type(name) ~= "string" or name == "" or Util.IsSecret(name) then return end
  if action == "whisper" then
    Util.Whisper(name)
  elseif action == "invite" then
    local to = Util.LinkName(name)
    local P = _G.C_PartyInfo
    if type(P) == "table" and type(P.InviteUnit) == "function" and type(to) == "string" then pcall(P.InviteUnit, to) end
  elseif action == "card" then
    if HSQ.MemberCard and HSQ.MemberCard.Show then HSQ.MemberCard:Show(name) end
  elseif W.NameMenuAct then
    W.NameMenuAct(action, name) -- (the kit's lines: star, note, check, copy, blacklist, ignore)
  end
end

---------------------------------------------------------------------------
-- Links shift-clicked from bags and chat go into a focused chat box
---------------------------------------------------------------------------
local hooked = false
local function hookLinks()
  if hooked or type(_G.hooksecurefunc) ~= "function" then return end
  local function onLink(text)
    if type(text) ~= "string" or Util.IsSecret(text) then return end
    for _, v in ipairs(CV.views) do
      local e = v.input
      if e and e:IsVisible() and e:HasFocus() == true then e:Insert(text) end
    end
  end
  local CFU = _G.ChatFrameUtil
  if CFU and type(CFU.InsertLink) == "function" then
    hooksecurefunc(CFU, "InsertLink", onLink); hooked = true
  elseif type(_G.ChatEdit_InsertLink) == "function" then
    hooksecurefunc("ChatEdit_InsertLink", onLink); hooked = true
  end
end

---------------------------------------------------------------------------
-- The view
---------------------------------------------------------------------------
local View = {}
View.__index = View

local function num(v, d) return type(v) == "number" and v or d end

-- A thin frame line round a dark box.
local function frameLines(f, alpha)
  local lines = {}
  for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
      { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
    local t = Util.Crisp(f:CreateTexture(nil, "BORDER"))
    t:SetPoint(spec[1]); t:SetPoint(spec[2])
    if spec[3] then t:SetHeight(1) else t:SetWidth(1) end
    t:SetColorTexture(HSQ.Skin:Role("trimLine", alpha))
    lines[i] = t
  end
  return lines
end

-- A dark text box with a grey hint while empty.
local function darkBox(parent, hint)
  local e = CreateFrame("EditBox", nil, parent)
  e:SetAutoFocus(false)
  e:SetTextInsets(8, 8, 0, 0)
  e:SetMaxLetters(255)
  e:SetFontObject(CV.Font() or "ChatFontNormal")
  local bg = e:CreateTexture(nil, "BACKGROUND")
  bg:SetAllPoints()
  bg:SetColorTexture(HSQ.Skin:Role("panel"))
  e.lines = frameLines(e, 0.45)
  e.hint = e:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  e.hint:SetPoint("LEFT", 10, 0)
  e.hint:SetPoint("RIGHT", -10, 0)
  e.hint:SetJustifyH("LEFT")
  e.hint:SetWordWrap(false)
  e.hint:SetText(hint or "")
  function e:UpdateHint()
    local t = self:GetText()
    self.hint:SetShown((type(t) ~= "string" or t == "") and self:HasFocus() ~= true)
  end
  local function frame(alpha) for _, t in ipairs(e.lines) do t:SetColorTexture(HSQ.Skin:Role("trimLine", alpha)) end end
  e:SetScript("OnEditFocusGained", function(self) frame(0.9); self:UpdateHint() end)
  e:SetScript("OnEditFocusLost", function(self) frame(0.45); self:UpdateHint() end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  return e
end

-- A new chat view for a channel key ("GUILD", "OFFICER", "FAMILY") on parent.
-- opts = { popped = true } for the pop-out window's view. Place it with v.panel.
function CV.New(parent, key, opts)
  opts = opts or {}
  local def, src = CV.CHANNELS[key], CV.SOURCES[key]
  local v = setmetatable({ key = key, def = def, src = src, entries = {}, popped = opts.popped and true or false,
    filter = "", dirty = true }, View)
  local helpKey = "tavern." .. def.hkey .. (v.popped and ".window" or "")
  CV.Font()
  hookLinks()

  local panel = CreateFrame("Frame", nil, parent)
  HSQ.Skin:MarkDark(panel)
  v.panel = panel
  local bg = panel:CreateTexture(nil, "BACKGROUND", nil, -8)
  bg:SetAllPoints()
  bg:SetColorTexture(HSQ.Skin:Role("void", 0.96))
  frameLines(panel, 0.8)

  -- top: search, then the size buttons and the pop-out button at the right
  local BAR_H, PAD = 30, 6
  v.search = darkBox(panel, L["Search messages or names"])
  v.search:SetHeight(22)
  v.search:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, -4)
  v.search:SetWidth(200)
  v.search:SetFontObject("GameFontHighlight")
  v.search:SetScript("OnTextChanged", function(self)
    self:UpdateHint()
    local t = Util.Trim(self:GetText() or "")
    if t ~= v.filter then v.filter = t; v.dirty = true; v:Refresh() end
  end)
  v.search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  HSQ.Help:Anchor(helpKey .. ".search", v.search)

  v.pop = W.Button(panel, L["Pop out"], 78, function() CV.PopOut(key) end, "stone")
  v.pop:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD - 2, -3)
  W.AttachHelp(v.pop, L["Pop out"], L["Opens this chat in its own window. It stays open when Hearthsquare is closed."])
  v.pop:SetShown(not v.popped)
  v.bigger = W.Button(panel, L["A+"], 34, function() CV.StepSize(1) end, "stone")
  v.bigger:SetPoint("TOPRIGHT", v.popped and panel or v.pop, v.popped and "TOPRIGHT" or "TOPLEFT", v.popped and (-PAD - 2) or -6, v.popped and -3 or 0)
  W.AttachHelp(v.bigger, L["Larger text"], L["Makes the words bigger in every chat view."])
  v.smaller = W.Button(panel, L["A-"], 34, function() CV.StepSize(-1) end, "stone")
  v.smaller:SetPoint("RIGHT", v.bigger, "LEFT", -4, 0)
  W.AttachHelp(v.smaller, L["Smaller text"], L["Makes the words smaller in every chat view."])
  HSQ.Help:Anchor(helpKey .. ".size", v.smaller, v.bigger)
  if not v.popped then HSQ.Help:Anchor(helpKey .. ".popout", v.pop) end
  local rule = Util.Crisp(panel:CreateTexture(nil, "BORDER"))
  rule:SetHeight(1)
  rule:SetPoint("TOPLEFT", panel, "TOPLEFT", 1, -BAR_H)
  rule:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -1, -BAR_H)
  rule:SetColorTexture(HSQ.Skin:Role("trimLine", 0.35))

  -- bottom: the message box across the width, and Send
  v.send = W.Button(panel, L["Send"], 70, function() v:Send() end)
  v.send:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -PAD - 2, PAD)
  v.input = darkBox(panel, src.placeholder())
  v.input:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", PAD + 2, PAD)
  v.input:SetPoint("RIGHT", v.send, "LEFT", -6, 0)
  v.input:SetHeight(26)
  v.input:SetScript("OnEnterPressed", function(self)
    local t = self:GetText()
    if type(t) ~= "string" or Util.Trim(t) == "" then self:ClearFocus() return end
    v:Send()
  end)
  v.input:SetScript("OnTextChanged", function(self) self:UpdateHint() end)
  HSQ.Help:Anchor(helpKey .. ".input", v.input)
  W.AttachHelp(v.input, L["Say something"], L["Type and press Enter. Shift-click an item to put its link in."])

  -- the lines
  local area = CreateFrame("Frame", nil, panel)
  area:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD + 2, -(BAR_H + 4))
  area:SetPoint("BOTTOMRIGHT", v.send, "TOPRIGHT", -14, 6)
  if area.SetClipsChildren then area:SetClipsChildren(true) end
  v.area = area
  HSQ.Help:Anchor(helpKey .. ".list", area)
  local smf = CreateFrame("ScrollingMessageFrame", nil, area)
  smf:SetAllPoints(area)
  v.smf = smf
  if smf.SetMaxLines then smf:SetMaxLines(2000) end
  if smf.SetFading then smf:SetFading(false) end
  if smf.SetScrollAllowed then smf:SetScrollAllowed(true) end
  if smf.SetHyperlinksEnabled then smf:SetHyperlinksEnabled(true) end
  -- (justify and wrap indent live on the shared font object: set on the frame,
  -- they would give it a private copy that no longer follows the size buttons)
  if CV.Font() and smf.SetFontObject then smf:SetFontObject(CV.Font()) end
  smf:EnableMouseWheel(true)
  local function wheel(_, delta) v:Scroll(num(delta, 0) * 3) end
  smf:SetScript("OnMouseWheel", wheel)
  panel:EnableMouseWheel(true)
  panel:SetScript("OnMouseWheel", wheel)
  smf:SetScript("OnHyperlinkClick", function(_, link, text, button) v:OnLink(link, text, button) end)
  smf:SetScript("OnHyperlinkEnter", function(_, link, text) v:OnLinkEnter(link, text) end)
  smf:SetScript("OnHyperlinkLeave", function() v:OnLinkLeave() end)
  if smf.SetOnScrollChangedCallback then smf:SetOnScrollChangedCallback(function() v:UpdateBar() end) end
  if smf.AddOnDisplayRefreshedCallback then smf:AddOnDisplayRefreshedCallback(function() v:Decorate() end) end
  v.bands = {}

  -- the kit's scroll bar (top = oldest), driving the message frame
  v.bar = W.ScrollBar(panel, function(value)
    local max = num(smf.GetMaxScrollRange and smf:GetMaxScrollRange(), 0)
    if smf.SetScrollOffset then smf:SetScrollOffset(math.floor(max - value + 0.5)) end
    v:UpdateBar()
  end)
  v.bar:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -PAD, -(BAR_H + 6))
  v.bar:SetPoint("BOTTOMRIGHT", v.send, "TOPRIGHT", 2, 8)

  -- jump back to the newest line when scrolled up
  v.jump = W.Button(panel, L["Jump to newest"], 120, function() v:JumpToNewest() end, "stone")
  v.jump:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", -4, 4)
  v.jump:SetFrameLevel(num(smf:GetFrameLevel(), 1) + 5)
  v.jump:Hide()

  v.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  v.empty:SetPoint("TOPLEFT", area, "TOPLEFT", 20, -30)
  v.empty:SetPoint("TOPRIGHT", area, "TOPRIGHT", -20, -30)
  v.empty:SetJustifyH("CENTER")
  v.empty:Hide()

  -- the name menu (the kit's dropdown list, opened at the pointer)
  local menu
  menu = W.Dropdown(panel, 210, {}, function(action) CV.Act(action, menu.target) end)
  menu:SetHeight(2)
  menu:SetAlpha(0)
  menu:EnableMouse(false)
  menu:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
  v.menu = menu

  -- the search box takes what the buttons leave, up to 260 px
  panel:SetScript("OnSizeChanged", function(_, w)
    if type(w) == "number" then v.search:SetWidth(math.max(120, math.min(260, w - (v.popped and 110 or 196) - 24))) end
    v:UpdateBar()
  end)

  -- new lines while shown; a hidden line (in an instance) is shown once, not kept
  HSQ:On(def.event or "CHAT_ADDED", function(ch)
    if src.matches(ch) and panel:IsVisible() then v:Update() end
  end)
  HSQ:On("CHAT_SECRET", function(ch, text, sender)
    if ch == key and panel:IsVisible() then v:AddLive(text, sender) end
  end)

  CV.views[#CV.views + 1] = v
  v:ApplySize()
  return v
end

-- The text size changed (or the view was just built).
function View:ApplySize()
  local font, size = CV.Font(), CV.Size()
  if font and self.smf.SetFontObject then self.smf:SetFontObject(font) end
  -- the same font object at a new size: the frame must measure its lines again
  if self.smf.OnFontObjectUpdated then self.smf:OnFontObjectUpdated() end
  if font then self.input:SetFontObject(font) end
  self.input:SetHeight(math.max(26, size + 12))
  local i = sizeIndex(size) or 2
  self.smaller:SetEnabledWhy(i > 1, L["This is the smallest size"])
  self.bigger:SetEnabledWhy(i < #CV.SIZES, L["This is the largest size"])
  self:UpdateBar()
end

function View:Context()
  local M = HSQ.Members
  return { color = self.def.color, lastRead = self.readMark, now = Util.Now(), me = M and M.me,
    prevDay = self.lastDay, newDone = self.newDone }
end

function View:Push(e)
  local id = #self.entries + 1
  self.entries[id] = e
  e.id = id
  local smf = self.smf
  if smf.AddMessage then pcall(smf.AddMessage, smf, CV.Format(e, id), e.r, e.g, e.b, e) end
end

-- Everything again: after a search, a new "new" line, or when the list was trimmed.
function View:Rebuild()
  local smf = self.smf
  if smf.Clear then smf:Clear() end
  self.entries, self.lastDay, self.newDone = {}, nil, nil
  local msgs = self.src.messages(self.filter)
  local entries, ctx = CV.BuildLines(msgs, self:Context())
  for _, e in ipairs(entries) do self:Push(e) end
  self.lastDay, self.newDone = ctx.prevDay, ctx.newDone
  self.lastMsg, self.dirty = msgs[#msgs], false
  self:Empty(#msgs == 0)
  if smf.ScrollToBottom then smf:ScrollToBottom() end
  self:UpdateBar()
end

-- Only what is new since the last look at the list; everything again when the
-- old lines moved.
function View:Update()
  if self.dirty then return self:Rebuild() end
  local msgs = self.src.messages(self.filter)
  local last = msgs[#msgs]
  if last == self.lastMsg then return end
  local from
  for i = #msgs, 1, -1 do
    if msgs[i] == self.lastMsg then from = i; break end
  end
  if not from and self.lastMsg ~= nil then return self:Rebuild() end
  local new = {}
  for i = (from or 0) + 1, #msgs do new[#new + 1] = msgs[i] end
  local entries, ctx = CV.BuildLines(new, self:Context())
  for _, e in ipairs(entries) do self:Push(e) end
  self.lastDay, self.newDone, self.lastMsg = ctx.prevDay, ctx.newDone, last
  self:Empty(#msgs == 0)
  self:UpdateBar()
end

function View:Refresh()
  local can = self.src.canSend()
  self.input:SetShown(can)
  self.send:SetShown(can)
  if self.dirty then self:Rebuild() else self:Update() end
end

function View:Empty(on)
  if on then
    self.empty:SetText(self.filter ~= "" and L["No match"] or self.src.empty())
    self.empty:Show()
  else
    self.empty:Hide()
  end
end

-- A hidden ("secret") line: shown once as the game would, never stored or matched.
function View:AddLive(text, sender)
  local smf = self.smf
  if not smf.AddMessage then return end
  local c = self.def.color
  pcall(function()
    local who = (not Util.IsSecret(sender) and type(sender) == "string") and (NAME_HEX .. (Util.FullName(sender) or sender) .. "|r: ") or ""
    smf:AddMessage(TIME_HEX .. date("%H:%M", Util.Now()) .. "|r  " .. who .. text, c[1], c[2], c[3], { kind = "live" })
  end)
  self:UpdateBar()
end

-- The tab (or window) came into view: lines since the last look get the "new" line.
function View:Shown()
  self.readMark = self.src.lastRead and self.src.lastRead() or nil
  self.dirty = true
end

-- The tab was left: what was there is read now; the "new" line goes.
function View:Left()
  if self.src.markRead then self.src.markRead() end
  self.readMark = nil
  self.dirty = true
  W.CloseDropdown()
end

function View:Send()
  local t = self.input:GetText()
  if type(t) ~= "string" or Util.Trim(t) == "" then return end
  self.src.send(t)
  self.input:SetText("")
end

function View:AtBottom()
  local off = self.smf.GetScrollOffset and self.smf:GetScrollOffset()
  return num(off, 0) <= 0
end

function View:Scroll(lines)
  local smf = self.smf
  if not (smf.GetScrollOffset and smf.SetScrollOffset) then return end
  smf:SetScrollOffset(math.max(0, num(smf:GetScrollOffset(), 0) + lines))
  self:UpdateBar()
end

function View:JumpToNewest()
  if self.smf.ScrollToBottom then self.smf:ScrollToBottom() end
  self:UpdateBar()
end

function View:UpdateBar()
  local smf = self.smf
  local max = num(smf.GetMaxScrollRange and smf:GetMaxScrollRange(), 0)
  local off = num(smf.GetScrollOffset and smf:GetScrollOffset(), 0)
  local visible = num(smf.GetNumVisibleLines and smf:GetNumVisibleLines(), nil)
  self.bar:SetRange(max, max - off, visible)
  self.jump:SetShown(off > 0)
end

-- After the message frame drew its lines: day lines centered, a faint band
-- behind a line that says my name.
function View:Decorate()
  for _, b in ipairs(self.bands) do b:Hide() end
  local lines = rawget(self.smf, "visibleLines")
  if type(lines) ~= "table" then return end
  local used, top = 0, num(self.area:GetTop(), nil)
  for _, fs in ipairs(lines) do
    local info = type(fs) == "table" and rawget(fs, "messageInfo")
    local e = type(info) == "table" and type(info.extraData) == "table" and info.extraData[1] or nil
    local kind = type(e) == "table" and e.kind or nil
    if fs.SetJustifyH then fs:SetJustifyH((kind == "day" or kind == "new") and "CENTER" or "LEFT") end
    if kind == "msg" and e.mention and fs:IsShown() then
      local ft = num(fs:GetTop(), nil)
      if not (top and ft and ft > top + 1) then
        used = used + 1
        local b = self.bands[used]
        if not b then
          b = self.area:CreateTexture(nil, "BACKGROUND")
          b:SetColorTexture(HSQ.Skin:Role("highlight"))
          self.bands[used] = b
        end
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 1)
        b:SetPoint("BOTTOMRIGHT", fs, "BOTTOMRIGHT", 4, -1)
        b:Show()
      end
    end
  end
end

local TIP_KINDS = { item = true, spell = true, enchant = true, quest = true, achievement = true, talent = true,
  currency = true, unit = true, instancelock = true, keystone = true, battlepet = true, mount = true, transmogappearance = true }

-- A click on a link in the lines: a name opens the name menu; anything else goes
-- to the game, as a click in chat does (shift-click puts it in this view's box).
function View:OnLink(link, text, button)
  if type(link) ~= "string" or Util.IsSecret(link) then return end
  local id = tonumber(link:match("^hsqchat:(%d+)$") or "")
  if id then
    local e = self.entries[id]
    if e and e.name then self:NameMenu(e.name) end
    return
  end
  if type(text) == "string" and not Util.IsSecret(text) and _G.IsShiftKeyDown and _G.IsShiftKeyDown()
    and self.input:HasFocus() == true then
    self.input:Insert(text)
    return
  end
  -- in a fight the game refuses a dressing room asked for by add-on code: open it first
  if HSQ.DressingRoom then HSQ.DressingRoom:Prepare(type(text) == "string" and not Util.IsSecret(text) and text or link) end
  if type(_G.SetItemRef) == "function" then pcall(_G.SetItemRef, link, text, button, self.smf) end
end

function View:OnLinkEnter(link)
  if type(link) ~= "string" or Util.IsSecret(link) then return end
  local id = tonumber(link:match("^hsqchat:(%d+)$") or "")
  if id then
    local e = self.entries[id]
    if not e then return end
    local card = HSQ.HoverCard
    if lookup(e.name) and card and card.Show then
      local ok, shown = pcall(card.Show, card, self.smf, e.name)
      if ok and shown == true then return end
    end
    GameTooltip:SetOwner(self.smf, "ANCHOR_CURSOR")
    GameTooltip:SetText(e.nameHex .. e.name .. "|r")
    GameTooltip:AddLine(L["Click for Whisper, Invite or the member card."], 1, 1, 1, true)
    GameTooltip:Show()
    return
  end
  local kind = link:match("^(%a+):")
  if not TIP_KINDS[kind] then return end
  GameTooltip:SetOwner(self.smf, "ANCHOR_CURSOR")
  if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then GameTooltip:Show() else GameTooltip:Hide() end
end

function View:OnLinkLeave()
  GameTooltip:Hide()
  if HSQ.HoverCard and HSQ.HoverCard.Hide then HSQ.HoverCard:Hide() end
end

function View:NameMenu(name)
  local opts = CV.MenuOptions(name)
  if #opts == 0 then return end
  local menu = self.menu
  menu.target = name
  menu.value = nil
  menu:SetOptions(opts)
  local x, y = 0, 0
  if _G.GetCursorPosition then x, y = _G.GetCursorPosition() end
  local s = num(UIParent:GetEffectiveScale(), 1)
  menu:ClearAllPoints()
  menu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", num(x, 0) / s, num(y, 0) / s)
  menu:Open()
end

---------------------------------------------------------------------------
-- A chat tab: the view, or a note while the chat is in its own window
---------------------------------------------------------------------------
function CV.Tab(f, key)
  local v = CV.New(f, key)
  v.panel:SetAllPoints(f)
  local note = CreateFrame("Frame", nil, f)
  note:SetAllPoints(f)
  local line = W.Text(note, L["This chat is in its own window"], "GameFontHighlight", "CENTER")
  line:SetPoint("CENTER", note, "CENTER", 0, 20)
  local back = W.Button(note, L["Bring it back"], 130, function() CV.BringBack(key) end, "stone")
  back:SetPoint("TOP", line, "BOTTOM", 0, -12)
  v.note, v.back = note, back
  local function sync()
    local popped = CV.IsPopped(key)
    v.panel:SetShown(not popped)
    note:SetShown(popped)
    return popped
  end
  function f:Refresh()
    if not sync() then v:Refresh() end
  end
  f:HookScript("OnShow", function() v:Shown(); v:JumpToNewest() end)
  f:HookScript("OnHide", function() v:Left() end)
  HSQ:On("CHAT_POP", function(k)
    if k == key and f:IsVisible() then
      if not sync() then v:Shown(); v:Refresh() end
    end
  end)
  sync()
  f.chatView = v
  return v
end

---------------------------------------------------------------------------
-- Pop-out: the chat in its own window, one per channel
---------------------------------------------------------------------------
CV.windows = {}
CV.MIN_W, CV.MIN_H = 340, 240

local function popState(key, make)
  local char = HSQ.DB and HSQ.DB.char
  if not char then return nil end
  if make then char.chatPop = char.chatPop or {} end
  local all = char.chatPop
  if not all then return nil end
  if make and type(all[key]) ~= "table" then all[key] = {} end
  return all[key]
end

function CV.IsPopped(key)
  local s = popState(key)
  return s ~= nil and s.open == true
end

local function savePlace(f, key)
  local s = popState(key, true)
  if not s then return end
  local point, _, relPoint, x, y = f:GetPoint(1)
  if type(point) == "string" then s.point, s.relPoint, s.x, s.y = point, relPoint, num(x, 0), num(y, 0) end
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) == "number" and type(h) == "number" then s.w, s.h = math.floor(w + 0.5), math.floor(h + 0.5) end
end

local function buildWindow(key)
  local def = CV.CHANNELS[key]
  local Skin = HSQ.Skin
  local frameName = "HearthsquareChat" .. key
  local f = CreateFrame("Frame", frameName, UIParent, "BackdropTemplate")
  local s = popState(key, true) or {}
  f:SetSize(math.max(CV.MIN_W, num(s.w, 460)), math.max(CV.MIN_H, num(s.h, 340)))
  if type(s.point) == "string" then
    f:SetPoint(s.point, UIParent, s.relPoint or s.point, num(s.x, 0), num(s.y, 0))
  else
    f:SetPoint("CENTER", 0, 0)
  end
  f:SetFrameStrata("MEDIUM")
  f:SetToplevel(true)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(CV.MIN_W, CV.MIN_H, 1600, 1200) elseif f.SetMinResize then f:SetMinResize(CV.MIN_W, CV.MIN_H) end
  -- Escape closes it (while its message box has the keys, Escape only leaves the box)
  table.insert(UISpecialFrames, frameName)

  local content, bar
  if Skin and Skin:Enabled() then
    local parts = Skin:Window(f, { title = L[def.label], logo = "chat" })
    f.parts = parts
    content, bar = parts.content, parts.bar
  else
    W.DialogBackdrop(f)
    Skin:MarkDark(f)
    local title = W.Text(f, L[def.label], "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 18, -14)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)
    bar = CreateFrame("Frame", nil, f)
    bar:SetPoint("TOPLEFT", 8, -6)
    bar:SetPoint("TOPRIGHT", -36, -6)
    bar:SetHeight(30)
    content = CreateFrame("Frame", nil, f)
    content:SetPoint("TOPLEFT", 12, -40)
    content:SetPoint("BOTTOMRIGHT", -12, 12)
  end
  bar:EnableMouse(true)
  bar:RegisterForDrag("LeftButton")
  bar:SetScript("OnDragStart", function() f:StartMoving() end)
  bar:SetScript("OnDragStop", function() f:StopMovingOrSizing(); savePlace(f, key) end)

  local v = CV.New(content, key, { popped = true })
  v.panel:SetAllPoints(content)
  f.view = v

  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -3, 3)
  grip:SetFrameLevel(num(f:GetFrameLevel(), 1) + 20)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function() f:StopMovingOrSizing(); savePlace(f, key); v:UpdateBar() end)
  f.grip = grip

  f:SetScript("OnShow", function() v:Shown(); v:Refresh(); v:JumpToNewest() end)
  f:SetScript("OnHide", function()
    v:Left()
    -- hidden with the whole interface (Alt+Z, a cinematic) or at logout: still open
    if CV.leaving or (UIParent.IsVisible and UIParent:IsVisible() == false) then return end
    local st = popState(key, true)
    if st and st.open then
      st.open = false
      HSQ:Fire("CHAT_POP", key)
    end
  end)
  return f
end

-- Lift a channel's chat into its own window (one per channel).
function CV.PopOut(key)
  local src = CV.SOURCES[key]
  if not src or (src.allowed and not src.allowed()) then return nil end
  local s = popState(key, true)
  if not s then return nil end
  s.open = true
  local f = CV.windows[key]
  if not f then
    f = buildWindow(key)
    CV.windows[key] = f
  end
  f:Show()
  f.view:Shown()
  f.view:Refresh()
  HSQ:Fire("CHAT_POP", key)
  return f
end

-- Close the window; the chat is back in its tab.
function CV.BringBack(key)
  local s = popState(key)
  if s then s.open = false end
  local f = CV.windows[key]
  if f then f:Hide() end
  HSQ:Fire("CHAT_POP", key)
end

function CV:OnEnable()
  HSQ:OnWoW("PLAYER_LOGOUT", function() CV.leaving = true end)
  -- windows that were open at logout open again, once the roster is in
  local function restore()
    local all = HSQ.DB and HSQ.DB.char and HSQ.DB.char.chatPop
    if type(all) ~= "table" then return end
    for _, key in ipairs({ "GUILD", "OFFICER", "FAMILY" }) do
      if type(all[key]) == "table" and all[key].open == true then CV.PopOut(key) end
    end
  end
  if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(3, restore) else restore() end
end
