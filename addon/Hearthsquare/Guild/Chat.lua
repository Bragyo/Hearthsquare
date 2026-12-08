-- Guild and officer chat history for the Tavern: kept on this PC, searchable,
-- with "new since you last looked". Sending uses the normal chat (Enter key).
local _, HSQ = ...
local Chat = HSQ:NewModule("Chat")
local Util, Settings = HSQ.Util, HSQ.Settings

Settings:Define({
  key = "chatKeep", category = "general", type = "choice", default = 500,
  choices = { { value = 200, label = "200 messages" }, { value = 500, label = "500 messages" }, { value = 1500, label = "1500 messages" } },
  label = "Chat history kept",
  help = "How many guild and officer chat messages the Tavern remembers on this computer.",
})

local function store()
  local g = HSQ.DB:Guild()
  if not g then return nil end
  g.chat = g.chat or { GUILD = {}, OFFICER = {}, read = {} }
  return g.chat
end

function Chat:Add(channel, text, sender)
  if Util.IsSecret(text) or Util.IsSecret(sender) or type(text) ~= "string" then
    -- a hidden ("secret") line is never stored or matched; an open chat view shows it once, as the game does
    if Util.IsSecret(text) or (type(text) == "string" and Util.IsSecret(sender)) then HSQ:Fire("CHAT_SECRET", channel, text, sender) end
    return
  end
  local s = store()
  if not s then return end
  local list = s[channel]
  list[#list + 1] = { t = Util.Now(), n = Util.FullName(sender) or "?", m = text }
  local keep = Settings:Get("chatKeep") or 500
  while #list > keep do table.remove(list, 1) end
  HSQ:Fire("CHAT_ADDED", channel)
end

-- The words of a line as they read on screen: color codes, link codes and
-- inline pictures taken out ("|cff..|Hitem:..|h[Diamond]|h|r" reads "[Diamond]").
function Chat.Plain(text)
  if type(text) ~= "string" or Util.IsSecret(text) then return "" end
  if not text:find("|", 1, true) then return text end
  text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
  text = text:gsub("|H.-|h(.-)|h", "%1"):gsub("|T.-|t", ""):gsub("|A.-|a", "")
  return text
end

-- Messages, optionally filtered by text or sender. The filter matches the words
-- as they read, never the hidden link codes.
function Chat:Messages(channel, filter)
  local s = store()
  local list = s and s[channel] or {}
  if not filter or filter == "" then return list end
  local f, out = filter:lower(), {}
  for _, m in ipairs(list) do
    if Chat.Plain(m.m):lower():find(f, 1, true) or m.n:lower():find(f, 1, true) then out[#out + 1] = m end
  end
  return out
end

-- How many messages arrived since the Tavern was last opened.
function Chat:Unread(channel)
  local s = store()
  if not s then return 0 end
  local read = s.read[channel] or 0
  local n = 0
  for i = #s[channel], 1, -1 do
    if s[channel][i].t > read then n = n + 1 else break end
  end
  return n
end

function Chat:MarkRead(channel)
  local s = store()
  if s then s.read[channel] = Util.Now() end
end

function Chat:LastRead(channel)
  local s = store()
  return s and s.read[channel] or 0
end

function Chat:Send(channel, text)
  text = Util.Trim(text or "")
  if text == "" then return end
  HSQ.Util.SendChat(text, channel)
end

function Chat:CanReadOfficer()
  if C_GuildInfo and C_GuildInfo.IsGuildOfficer then
    local ok, yes = pcall(C_GuildInfo.IsGuildOfficer)
    if ok then return yes and true or false end
  end
  return HSQ.Permissions:Can("officer.view")
end

function Chat:OnEnable()
  HSQ:OnWoW("CHAT_MSG_GUILD", function(text, sender) Chat:Add("GUILD", text, sender) end)
  HSQ:OnWoW("CHAT_MSG_OFFICER", function(text, sender) Chat:Add("OFFICER", text, sender) end)
end
