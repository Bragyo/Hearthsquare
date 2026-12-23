-- The support report: a short text a player can copy into a bug report
-- (version, game, settings, the add-on's last errors, never a name).
--
--   Support:Note(err)    Core/Init.lua calls this for every error HSQ.SafeCall
--                        catches. Keeps the last few, scrubbed. Never raises.
--   Support.Scrub(text)  takes out names (mine, the guild's, the roster's) and
--                        the folders of the player's computer.
--   Support:Report()     the report, one string, English on purpose (it is
--                        for the developer, so its lines are not translated).
--   Support:Show()       the small window with the report, selected, to copy.
-- Nothing here is sent anywhere: no addon message, no guild record.
local _, HSQ = ...
local Support = HSQ:NewModule("Support")
local L, Util = HSQ.L, HSQ.Util

Support.MAX_ERRORS = 5     -- errors kept
-- Where players leave the report (the user, 2026-12-14: a comment there, "for now").
Support.PAGE = "curseforge.com/wow/addons/hearthsquare"
Support.MAX_TEXT = 300     -- bytes of one error kept
local MAX_RAW = 600        -- bytes looked at before names are taken out
local MAX_VALUE = 24       -- bytes of a setting's value shown

-- The words of the report, plain English, in a local table (not through L).
local S = {
  head = "Hearthsquare support report",
  version = "Hearthsquare: ",
  lootData = "Loot Data: ",
  lootDataNone = "not installed",
  game = "Game: ",
  build = " (build ",
  language = "Language: ",
  theme = "Theme: ",
  window = "Window: ",
  off = "Features switched off: ",
  none = "none",
  changed = "Settings changed from the default: ",
  members = "Members on the roster: ",
  records = "Ledger records: ",
  sync = "Sync: ",
  syncIdle = "idle",
  syncBusy = " chains still being fetched",
  errors = "Last errors: ",
  ago = " ago",
  unknown = "unknown",
  hidden = "(hidden)",
}

local function safe(fn, ...)
  local ok, a, b, c, d = pcall(fn, ...)
  if ok then return a, b, c, d end
  return nil
end

---------------------------------------------------------------------------
-- Scrub: names and folders out of a text
---------------------------------------------------------------------------
local cache = { key = nil, list = nil }

-- A byte that is part of a word: an ASCII letter, a digit, "_", or any byte of
-- a letter outside ASCII (Lua's %w knows none of those, and names may be
-- written in any alphabet).
local function wordByte(b)
  return b ~= nil and (b >= 128 or b == 95 or (b >= 48 and b <= 57) or (b >= 65 and b <= 90) or (b >= 97 and b <= 122))
end

-- Every whole-word occurrence of `form` in text becomes "(name)". Plain text, no patterns.
local function takeOut(text, form)
  local a, b = text:find(form, 1, true)
  if not a then return text end
  local parts, from = {}, 1
  while a do
    if not wordByte(text:byte(a - 1)) and not wordByte(text:byte(b + 1)) then
      parts[#parts + 1] = text:sub(from, a - 1)
      parts[#parts + 1] = "(name)"
      from = b + 1
    end
    a, b = text:find(form, b + 1, true)
  end
  parts[#parts + 1] = text:sub(from)
  return table.concat(parts)
end

-- Every name to take out, longest first: the name written with a space and
-- with a hyphen (the game's link form), and each half of it alone (older
-- records kept only the first name).
local function nameList()
  local M = HSQ.Members
  local me = (M and M.me) or safe(Util.UnitName, "player")
  local guild = HSQ.DB and HSQ.DB.GuildKey and safe(HSQ.DB.GuildKey, HSQ.DB) or nil
  local key = tostring(M and M.version or 0) .. "|" .. tostring(me) .. "|" .. tostring(guild)
  if cache.key == key and cache.list then return cache.list end
  local seen, list = {}, {}
  local function add(name)
    if type(name) ~= "string" or Util.IsSecret(name) or #name < 2 then return end
    local forms = { name, (name:gsub("[ %-]", "-")), (name:gsub("[ %-]", " ")) }
    local first, last = Util.FirstName(name), Util.Surname(name)
    if type(last) == "string" and #last >= 3 then
      forms[#forms + 1] = last
      if type(first) == "string" and #first >= 3 then forms[#forms + 1] = first end
    end
    for _, form in ipairs(forms) do
      if not seen[form] then
        seen[form] = true
        list[#list + 1] = form
      end
    end
  end
  add(me)
  add(guild)
  if M and type(M.byName) == "table" then
    for name in pairs(M.byName) do add(name) end
  end
  table.sort(list, function(a, b)
    if #a ~= #b then return #a > #b end
    return a < b
  end)
  cache.key, cache.list = key, list
  return list
end

function Support.Scrub(text)
  if type(text) ~= "string" then return text end
  -- a path: everything before "Interface" goes, then any other user folder
  text = text:gsub("%a:[\\/][^\r\n]-[Ii]nterface[\\/]", "Interface\\")
  text = text:gsub("%a:[\\/][Uu]sers[\\/][^\\/%s]+", "(folder)")
  text = text:gsub("/[Hh]ome/[^/%s]+", "(folder)")
  for _, form in ipairs(nameList()) do text = takeOut(text, form) end
  return text
end

-- Cut at max bytes without breaking a letter in two.
local function cut(text, max)
  if #text <= max then return text end
  local n = max
  while n > 0 do
    local b = text:byte(n + 1)
    if not b or b < 128 or b >= 192 then break end
    n = n - 1
  end
  return text:sub(1, n)
end

---------------------------------------------------------------------------
-- The last errors
---------------------------------------------------------------------------
local mem = {} -- kept here until the saved data is loaded

local tidied = false

local function clean(list)
  local out = {}
  for _, e in ipairs(list) do
    if type(e) == "table" and type(e.msg) == "string" and type(e.t) == "number" then
      out[#out + 1] = { msg = cut(e.msg, Support.MAX_TEXT), t = e.t, n = math.max(1, math.floor(tonumber(e.n) or 1)) }
    end
  end
  while #out > Support.MAX_ERRORS do table.remove(out, 1) end
  return out
end

-- The list the errors live in: the account's saved data once it is there (what
-- was held in memory moves in), else memory.
local function errorList()
  local acc = HSQ.DB and HSQ.DB.Account and safe(HSQ.DB.Account, HSQ.DB)
  if type(acc) ~= "table" then return mem end
  if type(acc.supportErrors) ~= "table" then acc.supportErrors = {} end
  local saved = acc.supportErrors
  if not tidied then
    -- what an older or damaged save holds is checked once per session
    tidied = true
    local kept = clean(saved)
    for i = #saved, 1, -1 do saved[i] = nil end
    for _, e in ipairs(kept) do saved[#saved + 1] = e end
  end
  for _, e in ipairs(mem) do saved[#saved + 1] = e end
  for i = #mem, 1, -1 do mem[i] = nil end
  while #saved > Support.MAX_ERRORS do table.remove(saved, 1) end
  return saved
end

local function note(err)
  local text
  if type(err) == "string" then
    if Util.IsSecret(err) then text = S.hidden else text = err end
  else
    text = "(" .. type(err) .. ")"
  end
  text = Support.Scrub(cut(text, MAX_RAW))
  text = cut(text, Support.MAX_TEXT)
  local list = errorList()
  local now = Util.Now()
  for i, e in ipairs(list) do
    if e.msg == text then
      e.n, e.t = (tonumber(e.n) or 1) + 1, now
      table.remove(list, i)
      list[#list + 1] = e
      return
    end
  end
  list[#list + 1] = { msg = text, t = now, n = 1 }
  while #list > Support.MAX_ERRORS do table.remove(list, 1) end
end

-- An error caught by HSQ.SafeCall (Core/Init.lua calls this; it must never raise).
function Support:Note(err)
  pcall(note, err)
end

-- The errors kept, oldest first: { { msg, t, n } } (copies).
function Support:Errors()
  local out = {}
  local ok, list = pcall(errorList)
  if not ok then list = mem end
  for _, e in ipairs(clean(list)) do out[#out + 1] = e end
  return out
end

---------------------------------------------------------------------------
-- The report
---------------------------------------------------------------------------
local function howLong(seconds)
  if seconds < 90 then return string.format("%d s", math.max(0, math.floor(seconds))) end
  if seconds < 5400 then return string.format("%d min", math.floor(seconds / 60 + 0.5)) end
  if seconds < 172800 then return string.format("%d h", math.floor(seconds / 3600 + 0.5)) end
  return string.format("%d days", math.floor(seconds / 86400 + 0.5))
end

local function lootDataVersion()
  if not _G.HearthsquareLootData then return nil end
  local fn = (C_AddOns and C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  local v = fn and safe(fn, "Hearthsquare_LootData", "Version")
  if type(v) == "string" and v ~= "" then return Support.Scrub(cut(v, MAX_VALUE)) end
  return "loaded"
end

local function switchedOff()
  local F = HSQ.Features
  local out = {}
  if F and F.LIST and F.On then
    for _, def in ipairs(F.LIST) do
      if safe(F.On, F, def.id) == false then out[#out + 1] = def.id end
    end
  end
  return out
end

-- key=value of every switch, number or option that is not at its default.
local function changedSettings()
  local St = HSQ.Settings
  local out = {}
  if not (St and St.List and St.Get) then return out end
  for _, d in ipairs(St:List()) do
    if d.type == "toggle" or d.type == "range" or d.type == "choice" then
      local v = safe(St.Get, St, d.key)
      if v ~= nil and v ~= d.default then
        local shown
        if type(v) == "boolean" or type(v) == "number" then
          shown = tostring(v)
        elseif type(v) == "string" and not Util.IsSecret(v) then
          shown = Support.Scrub(cut(v, MAX_VALUE))
        end
        if shown then out[#out + 1] = tostring(d.key) .. "=" .. shown end
      end
    end
  end
  table.sort(out)
  return out
end

-- Ledger records per kind, counted from what is kept (nothing is asked of anybody).
local function recordCounts()
  local out, total = {}, 0
  local g = HSQ.DB and HSQ.DB.Guild and safe(HSQ.DB.Guild, HSQ.DB)
  local chains = type(g) == "table" and type(g.ledger) == "table" and g.ledger.chains
  if type(chains) ~= "table" then return out, 0 end
  for _, ch in pairs(chains) do
    if type(ch) == "table" and type(ch.e) == "table" and type(ch.st) == "table" then
      for s = 1, tonumber(ch.v) or 0 do
        local e = ch.e[s]
        if e and ch.st[s] == "a" and type(e.k) == "string" then
          out[e.k] = (out[e.k] or 0) + 1
          total = total + 1
        end
      end
    end
  end
  return out, total
end

function Support:Report()
  local lines = { S.head }
  local function add(text) lines[#lines + 1] = text end
  add(S.version .. tostring(HSQ.version))
  add(S.lootData .. (lootDataVersion() or S.lootDataNone))
  local gv, gb = safe(function() local v, b = _G.GetBuildInfo(); return v, b end)
  if type(gv) == "string" and not Util.IsSecret(gv) then
    add(S.game .. gv .. S.build .. tostring(gb) .. ")")
  else
    add(S.game .. S.unknown)
  end
  add(S.language .. tostring(HSQ.locale or (GetLocale and safe(GetLocale)) or S.unknown))
  local theme = HSQ.Settings and safe(HSQ.Settings.Get, HSQ.Settings, "theme")
  add(S.theme .. (type(theme) == "string" and Support.Scrub(cut(theme, MAX_VALUE)) or S.unknown))
  local win = HSQ.DB and HSQ.DB.char and HSQ.DB.char.window
  if type(win) == "table" and type(win.width) == "number" and type(win.height) == "number" then
    add(S.window .. math.floor(win.width + 0.5) .. "x" .. math.floor(win.height + 0.5))
  end
  local off = switchedOff()
  add(S.off .. (#off > 0 and table.concat(off, ", ") or S.none))
  local changed = changedSettings()
  add(S.changed .. (#changed > 0 and table.concat(changed, ", ") or S.none))
  local roster = HSQ.Members and HSQ.Members.byName
  if type(roster) == "table" then
    local n = 0
    for _ in pairs(roster) do n = n + 1 end
    add(S.members .. n)
  end
  local kinds, total = recordCounts()
  local names = {}
  for k in pairs(kinds) do names[#names + 1] = k end
  table.sort(names)
  local parts = {}
  for _, k in ipairs(names) do parts[#parts + 1] = k .. " " .. kinds[k] end
  add(S.records .. total .. (#parts > 0 and (" (" .. table.concat(parts, ", ") .. ")") or ""))
  local pending = HSQ.Sync and HSQ.Sync.Wanted and safe(HSQ.Sync.Wanted, HSQ.Sync)
  add(S.sync .. (type(pending) == "number" and pending > 0 and (pending .. S.syncBusy) or S.syncIdle))
  local errs = self:Errors()
  add(S.errors .. #errs)
  local now = Util.Now()
  for i = #errs, 1, -1 do
    local e = errs[i]
    local times = e.n > 1 and (" x" .. e.n) or ""
    add("- " .. howLong(now - e.t) .. S.ago .. times .. ": " .. Support.Scrub(e.msg))
  end
  return table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local FRAME_NAME = "HearthsquareSupport"

function Support:Show()
  local W = HSQ.Widgets
  if not (W and W.Button and W.Text) then return nil end
  local text = self:Report()
  local d = self.dialog
  if not d then
    d = CreateFrame("Frame", FRAME_NAME, UIParent, "BackdropTemplate")
    d:SetSize(520, 350)
    d:SetPoint("CENTER", 0, 40)
    d:SetFrameStrata("DIALOG")
    d:EnableMouse(true)
    W.DialogBackdrop(d)
    W.Dim(d, HSQ.MainWindow and HSQ.MainWindow.frame or nil)
    d.title = W.Text(d, L["Support report"], "GameFontNormalLarge", nil, true)
    d.title:SetPoint("TOPLEFT", 22, -18)
    d.hint = W.Text(d, L["Found a bug? Copy this report with Ctrl+C and leave it as a comment on Hearthsquare's CurseForge page. It holds no names."] .. "\n" .. Support.PAGE, "GameFontHighlightSmall")
    d.hint:SetPoint("TOPLEFT", d.title, "BOTTOMLEFT", 0, -6)
    d.hint:SetWidth(476) -- its height follows its words, and the report hangs under it
    d.hint:SetWordWrap(true)
    d.scroll = W.Scroll(d)
    d.scroll:SetPoint("TOPLEFT", d.hint, "BOTTOMLEFT", 0, -10)
    d.scroll:SetPoint("BOTTOMRIGHT", -34, 56)
    local box = CreateFrame("EditBox", nil, d.scroll.child)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetPoint("TOPLEFT", 0, 0)
    box:SetWidth(440)
    local function fit()
      local h = box.GetHeight and box:GetHeight()
      if type(h) == "number" then d.scroll.child:SetHeight(math.max(h, 200)) end
    end
    box:SetScript("OnTextChanged", function(self)
      if self.keep and self:GetText() ~= self.keep then self:SetText(self.keep) end
      fit()
    end)
    box:SetScript("OnEscapePressed", function() d:Hide() end)
    box:HookScript("OnEditFocusGained", function(self) if self.HighlightText then self:HighlightText() end end)
    d.box = box
    d.close = W.Button(d, L["Close"], 110, function() d:Hide() end, "stone")
    d.close:SetPoint("BOTTOMRIGHT", -20, 18)
    if _G.UISpecialFrames then table.insert(_G.UISpecialFrames, FRAME_NAME) end
    self.dialog = d
  end
  d.box.keep = text
  d.box:SetText(text)
  if d.box.SetCursorPosition then d.box:SetCursorPosition(0) end
  d:Show()
  d.box:SetFocus()
  if d.box.HighlightText then d.box:HighlightText() end
  return d
end

HSQ:RegisterSlash("support", function() Support:Show() end, L["a bug report to copy and leave as a comment on CurseForge"])
