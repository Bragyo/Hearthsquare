-- Be Prepared "Keep on me": the consumables I like to carry, how many I want of
-- each, and when to remind me that I am running low.
--
-- Mine alone: saved for this character on this computer. Nothing is sent to
-- anybody and nothing goes into the guild's records.
--
--   HSQ.DB.char.keep = {
--     lines  = { [itemId] = { n = wanted, low = remind below (nil: the same as n) } },
--     remind = { login = bool, dungeon = bool, low = bool },  -- missing means on
--   }
--
-- Reminders are small notices: at login, on entering a dungeon or raid, and when
-- a line drops below its level while playing. Never in combat: a reminder that
-- comes due in a fight waits for the fight to end.
local _, HSQ = ...
local Keep = HSQ:NewModule("Keep")
local L, Util = HSQ.L, HSQ.Util

Keep.MAX_LINES = 40
Keep.MAX_COUNT = 9999
Keep.MAX_ITEM = 9999999
Keep.SHOWN = 5 -- items named in one notice
local REMIND = { login = true, dungeon = true, low = true }
Keep.REMIND_KEYS = { "login", "dungeon", "low" }

local function whole(n, lo, hi)
  return type(n) == "number" and n == math.floor(n) and n >= lo and n <= hi
end

local function saved()
  local char = HSQ.DB and HSQ.DB.char
  if type(char) ~= "table" then return nil end
  if type(char.keep) ~= "table" then char.keep = {} end
  local k = char.keep
  if type(k.lines) ~= "table" then k.lines = {} end
  if type(k.remind) ~= "table" then k.remind = {} end
  return k
end

-- One saved line, read with care: wanted and low (low nil when it is the count).
local function readLine(id, line)
  if not whole(id, 1, Keep.MAX_ITEM) or type(line) ~= "table" then return nil end
  local n = line.n
  if not whole(n, 1, Keep.MAX_COUNT) then return nil end
  local low = line.low
  if not whole(low, 1, Keep.MAX_COUNT) or low >= n then low = nil end
  return n, low
end

-- The good saved lines: { { id, wanted, low } }, at most MAX_LINES (lowest item numbers first).
local function goodLines()
  local k = saved()
  local out = {}
  if not k then return out end
  for id, line in pairs(k.lines) do
    local n, low = readLine(id, line)
    if n then out[#out + 1] = { id = id, wanted = n, low = low } end
  end
  table.sort(out, function(a, b) return a.id < b.id end)
  for i = #out, Keep.MAX_LINES + 1, -1 do out[i] = nil end
  return out
end

local function itemName(id)
  local S = HSQ.Supplies
  if S and S.ItemName then
    local ok, name = pcall(S.ItemName, id)
    if ok and type(name) == "string" then return name end
  end
  return string.format(L["Item %d"], id)
end
Keep.ItemName = itemName

local function itemIcon(id)
  local S = HSQ.Supplies
  if S and S.ItemIcon then
    local ok, icon = pcall(S.ItemIcon, id)
    if ok and icon then return icon end
  end
  return "Interface\\Icons\\INV_Misc_QuestionMark"
end
Keep.ItemIcon = itemIcon

-- How many I carry: in my bags, and in my bank on top of that (as far as the
-- game tells it without the bank open). nil when the game hides the count.
local function carried(id)
  local C = _G.C_Item
  if not (C and C.GetItemCount) then return nil end
  local bags, total
  local ok, n = pcall(C.GetItemCount, id, false)
  if ok and not Util.IsSecret(n) and type(n) == "number" then bags = n end
  if bags == nil then return nil end
  local ok2, m = pcall(C.GetItemCount, id, true)
  if ok2 and not Util.IsSecret(m) and type(m) == "number" then total = m end
  return bags, math.max(0, (total or bags) - bags)
end
Keep.Carried = carried

---------------------------------------------------------------------------
-- The list
---------------------------------------------------------------------------
-- Every line, by name: { id, wanted, low, have, bank, short, known }.
-- known is false when the game hides the count (then have and bank are 0 and
-- the line is never short).
function Keep:Lines()
  local rows = {}
  for _, l in ipairs(goodLines()) do
    local have, bank = carried(l.id)
    local known = have ~= nil
    local r = { id = l.id, wanted = l.wanted, low = l.low, have = have or 0, bank = bank or 0, known = known,
      name = itemName(l.id) }
    r.short = known and r.have < (l.low or l.wanted) or false
    rows[#rows + 1] = r
  end
  table.sort(rows, function(a, b)
    if a.name ~= b.name then return a.name < b.name end
    return a.id < b.id
  end)
  return rows
end

-- Only the short lines.
function Keep:Short()
  local out = {}
  for _, r in ipairs(self:Lines()) do if r.short then out[#out + 1] = r end end
  return out
end

-- One line: { id, wanted, low } or nil.
function Keep:Get(id)
  local k = saved()
  if not k then return nil end
  local n, low = readLine(id, k.lines[id])
  if not n then return nil end
  return { id = id, wanted = n, low = low }
end

local warned = {} -- [id] = true: told this session it is low, until it is back above
local ready = false -- the first look at my bags is done (nothing before it counts as a drop)

-- Add a line or change one. low: remind below this many (nil or the count itself
-- means below the count). Returns true, or false and why.
function Keep:Set(id, wanted, low)
  local k = saved()
  if not k then return false end
  if not whole(id, 1, Keep.MAX_ITEM) then return false, L["Type an item number, or shift-click an item into the box."] end
  if not whole(wanted, 1, Keep.MAX_COUNT) then return false, L["Type a count from 1 to 9999."] end
  if low ~= nil and not whole(low, 1, Keep.MAX_COUNT) then return false, L["Type a count from 1 to 9999."] end
  if low ~= nil and low >= wanted then low = nil end
  if not readLine(id, k.lines[id]) and #goodLines() >= Keep.MAX_LINES then
    return false, L["Your list is full. Take a line off first."]
  end
  k.lines[id] = { n = wanted, low = low }
  -- a line I just set is no news: it only reminds me once it drops later
  local have = carried(id)
  warned[id] = (have ~= nil and have < (low or wanted)) or nil
  HSQ:Fire("KEEP_CHANGED")
  return true
end

function Keep:Remove(id)
  local k = saved()
  if not (k and k.lines[id] ~= nil) then return false end
  k.lines[id] = nil
  warned[id] = nil
  HSQ:Fire("KEEP_CHANGED")
  return true
end

function Keep:Reminds(key)
  if not REMIND[key] then return false end
  local k = saved()
  local v = k and k.remind[key]
  if type(v) == "boolean" then return v end
  return true
end

function Keep:SetRemind(key, on)
  local k = saved()
  if not (k and REMIND[key]) then return false end
  k.remind[key] = on and true or false
  HSQ:Fire("KEEP_CHANGED")
  return true
end

---------------------------------------------------------------------------
-- Reminders
---------------------------------------------------------------------------
local function fighting()
  local fn = _G.InCombatLockdown
  if not fn then
    local R = _G.C_RestrictedActions
    fn = R and R.InCombatLockdown
  end
  if not fn then return false end
  local ok, v = pcall(fn)
  return ok and not Util.IsSecret(v) and v and true or false
end
Keep.Fighting = fighting

-- "Major Healing Potion 3 / 10, Linen Bandage 0 / 20 and 2 more"
function Keep.Names(rows)
  local parts = {}
  for i = 1, math.min(Keep.SHOWN, #rows) do
    local r = rows[i]
    parts[i] = string.format("%s %d / %d", r.name or itemName(r.id), r.have or 0, r.wanted or 0)
  end
  local text = table.concat(parts, ", ")
  if #rows > Keep.SHOWN then text = string.format(L["%s and %d more"], text, #rows - Keep.SHOWN) end
  return text
end

local TEXTS = {
  login = function(names) return string.format(L["Running low: %s."], names) end,
  dungeon = function(names) return string.format(L["You go in short of: %s."], names) end,
  low = function(names) return string.format(L["Running low: %s."], names) end,
}

local function notice(kind, rows)
  local N = HSQ.Notify
  if #rows == 0 or not (N and N.Show) then return false end
  N:Show({ title = L["Keep on me"], text = TEXTS[kind](Keep.Names(rows)), icon = itemIcon(rows[1].id),
    onClick = function()
      local P = HSQ.BePrepared
      if P and P.Open then P:Open("keep") end
    end })
  Keep.last = { kind = kind, items = #rows }
  return true
end

local held = {} -- [kind] = true: came due in a fight, shown when it ends

-- The first look at my bags: whatever is short now is no news.
function Keep:Baseline()
  for _, r in ipairs(self:Short()) do warned[r.id] = true end
  ready = true
end

-- Show the login or dungeon reminder now (or after the fight). True when shown.
function Keep:Remind(kind)
  if kind ~= "login" and kind ~= "dungeon" then return false end
  if fighting() then held[kind] = true; return false end
  held[kind] = nil
  if not self:Reminds(kind) then return false end
  local rows = self:Short()
  for _, r in ipairs(rows) do warned[r.id] = true end
  return notice(kind, rows)
end

local lastStamp
-- After my bags changed: tell the pages when a count moved, and remind me of a
-- line that just dropped below its level (once, until it is back above).
function Keep:Check()
  local rows = self:Lines()
  local stamp = {}
  for i, r in ipairs(rows) do stamp[i] = r.id .. ":" .. (r.known and (r.have .. "+" .. r.bank) or "?") end
  stamp = table.concat(stamp, ",")
  if lastStamp ~= nil and stamp ~= lastStamp then HSQ:Fire("KEEP_CHANGED") end
  lastStamp = stamp
  if not ready then return false end
  if fighting() then held.low = true; return false end
  held.low = nil
  local fresh = {}
  for _, r in ipairs(rows) do
    if r.known then
      if r.short then
        if not warned[r.id] then fresh[#fresh + 1] = r end
        warned[r.id] = true
      else
        warned[r.id] = nil
      end
    end
  end
  if #fresh == 0 or not self:Reminds("low") then return false end
  return notice("low", fresh)
end

-- The fight is over: what came due in it.
function Keep:AfterFight()
  if held.login then self:Remind("login") end
  if held.dungeon then self:Remind("dungeon") end
  if held.low then self:Check() end
end

-- For the tests: forget this session's memory.
function Keep:_Reset()
  warned, held, ready, lastStamp = {}, {}, false, nil
end

local insideBefore = false
local function inDungeon()
  if not _G.IsInInstance then return false end
  local ok, inside, kind = pcall(_G.IsInInstance)
  if not ok or Util.IsSecret(inside) or Util.IsSecret(kind) then return nil end
  return inside and (kind == "party" or kind == "raid") or false
end

-- After a loading screen: the dungeon reminder once for each time I go in.
function Keep:Entered(first)
  local inside = inDungeon()
  if inside == nil then return false end
  local went = inside and not insideBefore
  insideBefore = inside
  if went and not first then return self:Remind("dungeon") end
  return false
end

function Keep:OnEnable()
  saved()
  local check = Util.Throttle(function() Keep:Check() end, 2)
  HSQ:OnWoW("BAG_UPDATE_DELAYED", check)
  HSQ:OnWoW("PLAYERBANKSLOTS_CHANGED", check)
  HSQ:OnWoW("PLAYER_REGEN_ENABLED", function() Keep:AfterFight() end)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function(isLogin, isReload)
    local first = (isLogin or isReload) and true or false
    C_Timer.After(4, function() Keep:Entered(first) end)
  end)
  C_Timer.After(8, function()
    Keep:Baseline()
    Keep:Remind("login")
  end)
end
