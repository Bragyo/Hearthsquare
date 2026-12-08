-- The Bounty Board: players to watch out for (ninja looters, scammers...).
-- The guild list is kept by officers; everyone can also keep a personal list.
-- You're warned when a listed player joins your group, whispers or trades you,
-- or when you hover them.
local _, HSQ = ...
local Bounty = HSQ:NewModule("Bounty")
local Ledger, Util, L, Settings = HSQ.Ledger, HSQ.Util, HSQ.L, HSQ.Settings

Bounty.CATEGORIES = { "ninja", "scam", "toxic", "other" }
Bounty.CATEGORY_LABEL = { ninja = "Ninja looter", scam = "Scammer", toxic = "Toxic", other = "Other" }

Settings:Define({
  key = "bountyWarn", category = "notifications", default = true,
  label = "Bounty Board warnings",
  help = "Warns you when a player on the Bounty Board joins your group, whispers you, trades with you, or when you hover over them.",
})

Ledger:RegisterKind("bounty", {
  right = "members.manage",
  validate = function(d)
    if type(d) ~= "table" or type(d.name) ~= "string" or #d.name > Util.NAME_MAX then return false end
    if d.deleted then return true end
    return (d.reason == nil or (type(d.reason) == "string" and #d.reason <= 200)) and (d.cat == nil or Bounty.CATEGORY_LABEL[d.cat] ~= nil)
  end,
})

-- One key for a player however the name was written ("Neo Andersons",
-- "neo-andersons").
local function key(name) return (Util.TypedName(name) or ""):lower() end

local function personal()
  local acc = HSQ.DB:Account()
  if not acc then return {} end
  acc.bounty = acc.bounty or {}
  return acc.bounty
end

-- All entries: { name, cat, reason, by, t, expires, guild = bool }
function Bounty:All()
  local out, seen = {}, {}
  local now = Util.Now()
  if HSQ.DB:GuildKey() then
    for name, e in pairs(Ledger:Latest("bounty", function(x) return key(x.d.name) end)) do
      local d = e.d
      if not d.deleted and (not d.expires or d.expires > now) then
        out[#out + 1] = { name = d.name, cat = d.cat or "other", reason = d.reason, by = Ledger.Author(e.c), t = e.t, expires = d.expires, guild = true }
        seen[name] = true
      end
    end
  end
  for k, d in pairs(personal()) do
    if not seen[k] and (not d.expires or d.expires > now) then
      out[#out + 1] = { name = d.name, cat = d.cat or "other", reason = d.reason, by = HSQ.Members.me, t = d.t, expires = d.expires, guild = false }
    end
  end
  table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
  return out
end

-- The entry for a player, by full name. An entry that names no surname (typed
-- that way, or written before surnames were kept) warns about every player
-- with that first name: better one warning too many than a scammer missed.
function Bounty:Find(name)
  if type(name) ~= "string" or Util.IsSecret(name) then return nil end
  local k = key(name)
  if k == "" then return nil end
  local first = key(Util.FirstName(Util.FullName(name)))
  local loose
  for _, b in ipairs(self:All()) do
    local bk = key(b.name)
    if bk == k then return b end
    if not loose and bk == first then loose = b end
  end
  return loose
end

-- Add to the guild board (officers) or the personal list.
function Bounty:Add(name, cat, reason, days, guild)
  name = Util.TypedName(name)
  if not name then return false end
  local entry = { name = name, cat = cat, reason = reason, expires = days and (Util.Now() + days * 86400) or nil }
  if guild then return Ledger:Add("bounty", entry) end
  entry.t = Util.Now()
  personal()[key(name)] = entry
  HSQ:Fire("BOUNTY_CHANGED")
  return true
end

function Bounty:Remove(name, guild)
  if guild then return Ledger:Add("bounty", { name = name, deleted = true }) end
  personal()[key(name)] = nil
  HSQ:Fire("BOUNTY_CHANGED")
  return true
end

-- One pasted line: "Neo Andersons - reason", "Neo-Andersons, reason",
-- "Neo: reason". Without a separator one or two words are the whole name; with
-- more, the first word is the name ("Neo-Andersons stole the loot").
local function importLine(line)
  line = Util.Trim(line)
  local name, reason = line:match("^(.-)%s+%-%s+(.*)$")
  if not name then name, reason = line:match("^([^,;:]+)[,;:]%s*(.*)$") end
  if not name then
    local _, words = line:gsub("%S+", "")
    if words <= 2 then name, reason = line, "" else name, reason = line:match("^(%S+)%s+(.*)$") end
  end
  return Util.TypedName(name), Util.Trim(reason or "")
end
Bounty._importLine = importLine

-- Import lines like "Name - reason" (e.g. pasted from another list).
function Bounty:Import(text, guild)
  local n = 0
  for line in (text or ""):gmatch("[^\r\n]+") do
    local name, reason = importLine(line)
    if name and #name >= 2 then
      if self:Add(name, "other", reason ~= "" and reason or nil, nil, guild) then n = n + 1 end
    end
  end
  return n
end

local warned = {}
function Bounty:Warn(name, where)
  if not Settings:Get("bountyWarn") then return end
  local b = self:Find(name)
  if not b then return end
  local k = key(b.name) .. where
  if warned[k] and GetTime() - warned[k] < 300 then return end
  warned[k] = GetTime()
  local text = string.format(L["%s is on the Bounty Board (%s)%s."], b.name, L[Bounty.CATEGORY_LABEL[b.cat] or b.cat],
    b.reason and (": " .. b.reason) or "")
  HSQ:Print("|cffff4040" .. text .. "|r")
  if HSQ.Notify then
    HSQ.Notify:Show({ title = L["Watch out"], text = text .. " " .. L[where], icon = "Interface\\Icons\\INV_Misc_Bone_HumanSkull_01" })
  end
end

function Bounty:CheckGroup()
  local names = HSQ.Raids.GroupNames()
  for _, n in ipairs(names) do if n ~= HSQ.Members.me then self:Warn(n, "They're in your group.") end end
end

function Bounty:OnEnable()
  HSQ:OnWoW("GROUP_ROSTER_UPDATE", Util.Throttle(function() Bounty:CheckGroup() end, 3))
  HSQ:OnWoW("CHAT_MSG_WHISPER", function(_, sender) Bounty:Warn(sender, "They whispered you.") end)
  HSQ:OnWoW("TRADE_SHOW", function()
    local name = Util.UnitName("NPC")
    if name then Bounty:Warn(name, "You're trading with them.") end
  end)
  local P = _G.TooltipDataProcessor
  local E = _G.Enum and _G.Enum.TooltipDataType
  if P and P.AddTooltipPostCall and E and E.Unit then
    P.AddTooltipPostCall(E.Unit, function(tooltip)
      if tooltip ~= GameTooltip or not Settings:Get("bountyWarn") then return end
      local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
      -- in a dungeon or raid the game hides the unit ("secret"); giving a
      -- hidden value to a game function is an error, so stop before that
      if not ok or type(unit) ~= "string" or Util.IsSecret(unit) then return end
      local okP, isPlayer = pcall(_G.UnitIsPlayer, unit)
      if not okP or Util.IsSecret(isPlayer) or not isPlayer then return end
      local name = Util.UnitName(unit)
      local b = name and Bounty:Find(name)
      if b then
        tooltip:AddLine("|cffff4040" .. L["Bounty Board: "] .. L[Bounty.CATEGORY_LABEL[b.cat] or b.cat] .. "|r")
        if b.reason then tooltip:AddLine(b.reason, 1, 0.6, 0.6, true) end
      end
    end)
  end
end
