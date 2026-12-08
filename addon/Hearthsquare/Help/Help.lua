-- The page helper's core: the help texts (by help key), the controls pages
-- name for the tutorials, which page and tab is in view, and what the player
-- has read and finished (saved per account). See docs/SCREENS-PLAN.md, section C.
--
-- A help key is "section", "section.tab" or "section.tab.subtab" (the War Room's
-- Be Prepared tab on My list: "warroom.prepared.mine"). Help:Get falls back from
-- the longest key to the shortest, so one entry can cover a page and its tabs.
--
-- For page authors:
--   HSQ.Help:Add(key, entry)            the texts (Help/HelpData.lua)
--   HSQ.Help:Anchor(name, frame[, to])  name a control once, where it is built;
--                                       with `to`, the lit area runs from frame to `to`
--   Tabs report themselves: a section body's `tab` (W.TabbedSection keeps it) or
--   `tabs.selected`. A row of sub-tabs inside a tab says so with Help:SubTabs.
local _, HSQ = ...
local Help = HSQ:NewModule("Help")
local L = HSQ.L

Help.MAX_TEXT = 200
Help.entries = {}  -- [key] = entry
Help.anchors = {}  -- [name] = { frame, to }
Help.subtabs = {}  -- ["section.tab"] = { get = fn, select = fn }

---------------------------------------------------------------------------
-- Texts
---------------------------------------------------------------------------
-- entry = { title, purpose, can = { three lines }, tips = { lines }, needs = text,
--           waits = "this page fills when ..." (for the "Nothing to show yet" line),
--           version = number (raise it when the tutorial changes a lot),
--           steps = { { at = anchor name, text, view = help key (another tab) } } }
function Help:Add(key, entry)
  if type(key) ~= "string" or key == "" or type(entry) ~= "table" then return nil end
  entry.key = key
  entry.version = tonumber(entry.version) or 1
  entry.can = entry.can or {}
  entry.tips = entry.tips or {}
  entry.steps = entry.steps or {}
  self.entries[key] = entry
  return entry
end

function Help:Has(key) return type(key) == "string" and self.entries[key] ~= nil end

local function parentKey(key) return key:match("^(.+)%.[^%.]+$") end
Help.ParentKey = parentKey

-- The entry for a key, falling back to its tab and then its section: entry, key found.
function Help:Get(key)
  while type(key) == "string" do
    local e = self.entries[key]
    if e then return e, key end
    key = parentKey(key)
  end
  return nil
end

---------------------------------------------------------------------------
-- Anchors: the controls the tutorials point at
---------------------------------------------------------------------------
function Help:Anchor(name, frame, to)
  if type(name) ~= "string" or type(frame) ~= "table" then return frame end
  self.anchors[name] = { frame = frame, to = type(to) == "table" and to or nil }
  return frame
end

-- The frame (and the far corner's frame, if any) registered under a name.
function Help:AnchorFrame(name)
  local a = self.anchors[name]
  if not a then return nil end
  return a.frame, a.to
end

-- The control is there and on screen.
function Help:AnchorVisible(name)
  local f = self:AnchorFrame(name)
  if not f or type(f.IsVisible) ~= "function" then return false end
  local ok, v = pcall(f.IsVisible, f)
  return ok and v == true
end

---------------------------------------------------------------------------
-- Which page and tab is in view
---------------------------------------------------------------------------
-- A row of sub-tabs inside a tab: get() returns the picked one's key,
-- select(key) shows it (a view change only).
function Help:SubTabs(prefix, get, select)
  self.subtabs[prefix] = { get = get, select = select }
end

local function tabOf(body)
  if type(body) ~= "table" then return nil end
  local tab = rawget(body, "tab")
  if type(tab) == "string" then return tab end
  local bar = rawget(body, "tabs")
  if type(bar) == "table" and type(bar.selected) == "string" then return bar.selected end
  return nil
end

-- The help key of what the main window shows, or nil while it shows nothing.
function Help:CurrentKey()
  local MW = HSQ.MainWindow
  local id = MW and MW.current
  if type(id) ~= "string" then return nil end
  local page = MW.pages and MW.pages[id]
  local tab = tabOf(page and page.body)
  if not tab then return id end
  local key = id .. "." .. tab
  local sub = self.subtabs[key]
  if sub and sub.get then
    local ok, s = pcall(sub.get)
    if ok and type(s) == "string" and s ~= "" then key = key .. "." .. s end
  end
  return key
end

-- Show the page (and tab, and sub-tab) a key names. Only changes the view.
function Help:GoTo(key)
  local MW = HSQ.MainWindow
  if type(key) ~= "string" or not (MW and MW.Open) then return false end
  local section, rest = key:match("^([^%.]+)%.?(.*)$")
  if not section then return false end
  if MW.current ~= section or not (MW.frame and MW.frame:IsShown()) then MW:Open(section) end
  if MW.current ~= section then return false end
  local tab, sub = rest:match("^([^%.]+)%.?(.*)$")
  if tab then
    local body = MW.pages[section] and MW.pages[section].body
    local bar = body and rawget(body, "tabs")
    if tabOf(body) ~= tab and type(bar) == "table" and type(bar.Select) == "function" then
      HSQ.SafeCall(bar.Select, bar, tab)
    end
    local s = sub ~= "" and self.subtabs[section .. "." .. tab]
    if s and s.select then
      local ok, now = pcall(s.get)
      if not (ok and now == sub) then HSQ.SafeCall(s.select, sub) end
    end
  end
  self:Changed()
  return true
end

-- Called when the page or tab may have changed: tells the helper's parts.
function Help:Changed()
  local key = self:CurrentKey()
  if key == self.lastKey then return end
  self.lastKey = key
  HSQ:Fire("HELP_KEY_CHANGED", key)
end

---------------------------------------------------------------------------
-- Saved state (HSQ.DB:Account().help)
--   read[key] = true         the info was opened
--   done[key] = version      the tutorial was finished, with its text version
--   step[key] = n            the step reached in an unfinished tutorial
--   hinted = true            the first-time hint was shown
-- Whether dots show is the setting "helpDots" (account-wide).
---------------------------------------------------------------------------
local scratch -- used before saved data is loaded (never in the game)
function Help:State()
  local acc = HSQ.DB and HSQ.DB.root and HSQ.DB:Account()
  local s
  if acc then
    s = acc.help
    if type(s) ~= "table" then s = {}; acc.help = s end
  else
    scratch = scratch or {}
    s = scratch
  end
  if type(s.read) ~= "table" then s.read = {} end
  if type(s.done) ~= "table" then s.done = {} end
  if type(s.step) ~= "table" then s.step = {} end
  return s
end

function Help:MarkRead(key)
  if type(key) ~= "string" then return end
  local s = self:State()
  if not s.read[key] then
    s.read[key] = true
    HSQ:Fire("HELP_STATE_CHANGED")
  end
end

function Help:IsRead(key) return type(key) == "string" and self:State().read[key] == true end

-- "done", "updated" (finished, but the texts changed since) or nil.
function Help:Done(key)
  local e = self.entries[key]
  local v = type(key) == "string" and self:State().done[key]
  if not (e and type(v) == "number") then return nil end
  return v >= e.version and "done" or "updated"
end

function Help:MarkDone(key)
  local e = self.entries[key]
  if not e then return end
  local s = self:State()
  s.done[key] = e.version
  s.step[key] = nil
  HSQ:Fire("HELP_STATE_CHANGED")
end

function Help:SetStep(key, n)
  if type(key) ~= "string" then return end
  self:State().step[key] = (type(n) == "number" and n > 1) and n or nil
end

function Help:Step(key)
  local n = type(key) == "string" and self:State().step[key]
  return type(n) == "number" and n or nil
end

function Help:DotsOn() return HSQ.Settings:Get("helpDots") ~= false end

-- The small gold dot: the page has help, the info was never opened, the
-- first-time hint has been shown, and dots are on.
function Help:ShowDot(key)
  local e, found = self:Get(key)
  if not e then return false end
  local s = self:State()
  return self:DotsOn() and s.hinted == true and not s.read[found]
end

-- "Reset tutorials": everything read and finished is forgotten.
function Help:Reset()
  local acc = HSQ.DB and HSQ.DB.root and HSQ.DB:Account()
  if acc then acc.help = nil else scratch = nil end
  self:State()
  HSQ:Fire("HELP_STATE_CHANGED")
end

---------------------------------------------------------------------------
-- Settings: the Help group
---------------------------------------------------------------------------
HSQ.Settings:DefineCategory("help", L["Help"], 80)

HSQ.Settings:Define({
  key = "helpDots", category = "help", scope = "account", default = true,
  label = "Show a dot on pages I have not read",
  help = "A small gold dot on the question mark of a page whose help you have not opened yet.",
  onChange = function() HSQ:Fire("HELP_STATE_CHANGED") end,
})

-- Two buttons (the Settings page shows type "button" as a button).
HSQ.Settings:Define({
  key = "helpReset", category = "help", type = "button",
  label = "Reset tutorials",
  help = "Forgets which help pages you read and which tutorials you finished.",
  run = function()
    HSQ.Widgets.Confirm("HSQ_HELP_RESET", L["Forget which help pages you read and which tutorials you finished?"],
      function() Help:Reset() end)
  end,
})

HSQ.Settings:Define({
  key = "helpIndex", category = "help", type = "button",
  label = "All help",
  help = "Every page and tab in one list, with a tick on the tutorials you finished.",
  run = function() if HSQ.HelpPanel then HSQ.HelpPanel:OpenIndex() end end,
})
