-- Guild info for the Town Hall: message of the day, guild info text, the guild
-- log and ranks. Editing uses the game's own permissions.
local _, HSQ = ...
local Info = HSQ:NewModule("GuildInfo")
local Util, L = HSQ.Util, HSQ.L

local function safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
end

function Info:MOTD()
  local v = safe((C_GuildInfo and C_GuildInfo.GetMOTD) or _G.GetGuildRosterMOTD)
  return (type(v) == "string" and not Util.IsSecret(v)) and v or ""
end

function Info:Text()
  local v = safe((C_GuildInfo and C_GuildInfo.GetInfoText) or _G.GetGuildInfoText)
  return (type(v) == "string" and not Util.IsSecret(v)) and v or ""
end

local function officer() return safe(C_GuildInfo and C_GuildInfo.IsGuildOfficer) and true or false end
function Info:CanEditMOTD()
  if _G.CanEditMOTD then return safe(_G.CanEditMOTD) and true or false end
  return officer()
end
function Info:CanEditText()
  if _G.CanEditGuildInfo then return safe(_G.CanEditGuildInfo) and true or false end
  return officer()
end

function Info:SetMOTD(text)
  if not self:CanEditMOTD() then return false end
  local fn = (C_GuildInfo and C_GuildInfo.SetMOTD) or _G.GuildSetMOTD
  if not fn then return false end
  return (pcall(fn, text))
end

function Info:SetText(text)
  if not self:CanEditText() then return false end
  local fn = (C_GuildInfo and C_GuildInfo.SetInfoText) or _G.SetGuildInfoText
  if not fn then return false end
  return (pcall(fn, text))
end

-- The game's guild log (joins, promotions...). Asks the game for it first.
function Info:RequestLog()
  safe(_G.QueryGuildEventLog)
end

Info.LOG_TEXT = {
  invite = "%s invited %s", join = "%s joined the guild", promote = "%s promoted %s to %s",
  demote = "%s demoted %s to %s", remove = "%s removed %s", quit = "%s left the guild",
}

function Info:Log(filter)
  local out = {}
  local n = safe(_G.GetNumGuildEvents) or 0
  for i = n, 1, -1 do
    local kind, p1, p2, rank, year, month, day, hour = safe(_G.GetGuildEventInfo, i)
    if type(kind) == "string" then
      local a, b = Util.FullName(p1) or "?", Util.FullName(p2) or "?"
      local text = string.format(L[Info.LOG_TEXT[kind] or "%s %s"], a, b, tostring(rank or ""))
      local ago = ((year or 0) * 365 + (month or 0) * 30 + (day or 0)) * 86400 + (hour or 0) * 3600
      local row = { kind = kind, text = text, t = Util.Now() - ago, a = a, b = b, rank = (type(rank) == "string" and rank ~= "") and rank or nil }
      if not filter or filter == "" or text:lower():find(filter:lower(), 1, true) then out[#out + 1] = row end
    end
  end
  return out
end

-- Ranks with member counts.
function Info:Ranks()
  local names = HSQ.Members:RankNames()
  local counts = {}
  for _, m in pairs(HSQ.Members.byName) do if m.rank then counts[m.rank] = (counts[m.rank] or 0) + 1 end end
  local out = {}
  for r, name in pairs(names) do out[#out + 1] = { rank = r, name = name, count = counts[r] or 0 } end
  table.sort(out, function(a, b) return a.rank < b.rank end)
  return out
end

function Info:OnEnable()
  HSQ:OnWoW("GUILD_EVENT_LOG_UPDATE", function() HSQ:Fire("GUILD_LOG_UPDATED") end)
  HSQ:OnWoW("GUILD_MOTD", function() HSQ:Fire("GUILD_INFO_UPDATED") end)
end
