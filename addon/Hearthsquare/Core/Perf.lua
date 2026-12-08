-- Performance and storage: "/hsq perf" and the Storage page's numbers.
local ADDON, HSQ = ...
local Perf = HSQ:NewModule("Perf")
local Util, Encode, L = HSQ.Util, HSQ.Encode, HSQ.L

-- Approximate saved size of a table (its serialized length).
local function sizeOf(t)
  if t == nil then return 0 end
  local ok, s = pcall(Encode.Serialize, t)
  return ok and #s or 0
end

function Perf:MemoryKB()
  local update = _G.UpdateAddOnMemoryUsage
  local get = _G.GetAddOnMemoryUsage
  if not get then return nil end
  if update then pcall(update) end
  local ok, kb = pcall(get, ADDON)
  return ok and kb or nil
end

-- Storage sections shown on the Storage page. `clear` is nil when a section
-- must not be cleared by hand.
function Perf:Storage()
  local DB = HSQ.DB
  local g = DB:Guild()
  local sections = {
    { id = "ledger", label = L["Records (points, loot, rights)"], bytes = g and sizeOf(g.ledger) or 0,
      help = L["Permanent records. Can't be cleared here: they would come back from guildmates."] },
    { id = "roster", label = L["Roster memory"], bytes = g and sizeOf(g.roster) or 0,
      help = L["Last-known details of guildmates, for when the game hides them (inside instances)."],
      scope = "computer", -- only what this computer remembers; the guild is not touched
      clear = function() if g then g.roster = {} end end },
    { id = "settings", label = L["Settings"], bytes = sizeOf(DB.root and DB.root.profiles) + sizeOf(DB.char and DB.char.settings),
      help = L["Your settings and profiles."] },
  }
  local total = 0
  for _, s in ipairs(sections) do total = total + s.bytes end
  return sections, total
end

-- The last minute (Core/Work.lua's readout): messages received and sent, the
-- milliseconds Hearthsquare's own work took, and the costliest sources.
function Perf:Minute()
  local Meter = HSQ.Work.Meter
  local recv, sent, ms = Meter.Total()
  return recv, sent, ms, Meter.List()
end

-- The costliest sources as lines for a tooltip ("LE: 12 messages, 30 ms").
function Perf:MinuteLines(max)
  local _, _, _, list = self:Minute()
  local out = {}
  for i, s in ipairs(list) do
    if i > (max or 6) then break end
    out[#out + 1] = string.format("%s: %s, %.0f ms", s.key,
      Util.Plural(s.recv + s.sent, L["1 message"], L["%d messages"]), s.ms)
  end
  return out
end

function Perf:Report()
  local Comm, Ledger, Members = HSQ.Comm, HSQ.Ledger, HSQ.Members
  local kb = self:MemoryKB()
  local _, stored = self:Storage()
  local chains, entries = Ledger:Stats()
  local s = Comm.stats
  HSQ:Print(L["Performance report"])
  HSQ:Print(string.format("  %s: %s", L["Memory"], kb and string.format("%.0f KB", kb) or "?"))
  HSQ:Print(string.format("  %s: %s", L["Saved data"], Util.FormatBytes(stored)))
  HSQ:Print(string.format("  %s: %d (%d %s)", L["Guild members"], Members.count, Members.online, L["online"]))
  HSQ:Print(string.format("  %s: %d %s, %d %s", L["Records"], entries, L["entries"], chains, L["chains"]))
  HSQ:Print(string.format("  %s: %d %s, %d %s, %d %s, %d %s", L["Messages"], s.sent, L["sent"],
    s.received, L["received"], s.throttled, L["slowed by the game"], Comm:QueueLength(), L["waiting"]))
  local recv, sent, ms = self:Minute()
  HSQ:Print(string.format("  %s: %d %s, %d %s", L["Messages a minute"], recv, L["received"], sent, L["sent"]))
  HSQ:Print(string.format("  %s: %.0f ms", L["Time used in the last minute"], ms))
  if self.lastOpenMs then
    HSQ:Print(string.format("  %s: %.1f ms", L["Window last opened in"], self.lastOpenMs))
  end
end

HSQ:RegisterSlash("perf", function() Perf:Report() end, L["performance report"])
