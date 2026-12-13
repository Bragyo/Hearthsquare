-- Officer tools: trial members, inactive members, promotion suggestions, notes
-- and rank actions (using the game's own guild functions and permissions),
-- and the pre-filled invite helper.
local _, HSQ = ...
local Officer = HSQ:NewModule("Officer")
local Ledger, Util, L, Settings = HSQ.Ledger, HSQ.Util, HSQ.L, HSQ.Settings

Settings:Define({
  key = "inactiveDays", category = "general", type = "choice", default = 30,
  choices = { { value = 14, label = "14 days" }, { value = 30, label = "30 days" }, { value = 60, label = "60 days" }, { value = 90, label = "90 days" } },
  label = "Inactive after",
  help = "The Officers' Quarters lists members who haven't been online for this long.",
})

Ledger:RegisterKind("trial", {
  right = "members.manage",
  validate = function(d)
    return type(d) == "table" and type(d.name) == "string" and (d.status == "trial" or d.status == "passed" or d.status == "ended")
      and (d.days == nil or (type(d.days) == "number" and d.days > 0 and d.days <= 120))
  end,
})

function Officer:Trials()
  local out = {}
  for name, e in pairs(Ledger:Latest("trial", "name")) do
    local d = e.d
    out[#out + 1] = { name = name, status = d.status, start = d.start or e.t, days = d.days or 14, note = d.note,
      due = (d.start or e.t) + (d.days or 14) * 86400 }
  end
  table.sort(out, function(a, b) return a.due < b.due end)
  return out
end

function Officer:StartTrial(name, days, note)
  return Ledger:Add("trial", { name = name, status = "trial", start = Util.Now(), days = days or 14, note = note })
end

function Officer:EndTrial(name, passed)
  local cur = Ledger:Latest("trial", "name")[name]
  return Ledger:Add("trial", { name = name, status = passed and "passed" or "ended", start = cur and cur.d.start, days = cur and cur.d.days,
    note = cur and cur.d.note })
end

Officer.TRIAL_MAX_DAYS = 120 -- what the record's validator allows

-- How many days a trial lasts once it is extended by `extra` days: from its end, or
-- from now when it is already over, so an extension always gives that much time.
-- Nil when that would pass the longest trial a record can hold.
function Officer.ExtendedDays(start, days, now, extra)
  if type(start) ~= "number" or type(days) ~= "number" or type(now) ~= "number" then return nil end
  local due = start + days * 86400
  local newDue = math.max(due, now) + (extra or 7) * 86400
  local total = math.ceil((newDue - start) / 86400)
  if total > Officer.TRIAL_MAX_DAYS then return nil end
  return total
end

-- Give a trial more time (one week by default): the same record as starting it, with
-- a longer length, so it is on trial again whatever it was before.
function Officer:ExtendTrial(name, extra)
  local cur = Ledger:Latest("trial", "name")[name]
  if not cur then return false, "unknown" end
  local d = cur.d
  local start = d.start or cur.t
  local total = Officer.ExtendedDays(start, d.days or 14, Util.Now(), extra or 7)
  if not total then return false, "long" end
  return Ledger:Add("trial", { name = name, status = "trial", start = start, days = total, note = d.note })
end

-- Members offline longer than the setting (needs the game's last-online times).
function Officer:Inactive()
  local limit = (Settings:Get("inactiveDays") or 30) * 86400
  local out, now = {}, Util.Now()
  for _, m in pairs(HSQ.Members.byName) do
    if not m.online and m.lastSeen and now - m.lastSeen > limit then
      out[#out + 1] = { name = m.name, rank = m.rankName, days = math.floor((now - m.lastSeen) / 86400) }
    end
  end
  table.sort(out, function(a, b) return a.days > b.days end)
  return out
end

-- Suggestions: trials that are due, with attendance to help decide.
function Officer:Suggestions()
  local out, now = {}, Util.Now()
  local att = HSQ.Raids:Attendance(HSQ.Teams:Default(), 10)
  for _, t in ipairs(self:Trials()) do
    if t.status == "trial" and now >= t.due then
      local a = att[t.name]
      local pct = a and math.floor(a.pct * 100 + 0.5) or 0
      out[#out + 1] = { name = t.name, text = string.format(L["%s's trial is over (attendance %d%%). Promote or end it?"], t.name, pct),
        good = pct >= 60 }
    end
  end
  return out
end

---------------------------------------------------------------------------
-- Game guild actions (each from a click; the game checks permissions too)
---------------------------------------------------------------------------
local function rosterIndex(name)
  local n = GetNumGuildMembers() or 0
  for i = 1, n do
    local full = GetGuildRosterInfo(i)
    if Util.FullName(full) == name then return i, full end -- full: the name exactly as the roster gives it
  end
end

local function call(fnName, ...)
  local fn = _G[fnName]
  if type(fn) ~= "function" then return false, "missing" end
  local ok, err = pcall(fn, ...)
  return ok, err
end

function Officer:Promote(name)
  local _, full = rosterIndex(name)
  if C_GuildInfo and C_GuildInfo.Promote then return pcall(C_GuildInfo.Promote, full or Util.LinkName(name)) end
  return call("GuildPromote", full or Util.LinkName(name))
end

function Officer:Demote(name)
  local _, full = rosterIndex(name)
  if C_GuildInfo and C_GuildInfo.Demote then return pcall(C_GuildInfo.Demote, full or Util.LinkName(name)) end
  return call("GuildDemote", full or Util.LinkName(name))
end

function Officer:Remove(name)
  local _, full = rosterIndex(name)
  if C_GuildInfo and C_GuildInfo.Uninvite then return pcall(C_GuildInfo.Uninvite, full or Util.LinkName(name)) end
  local m = HSQ.Members:Get(name)
  if C_GuildInfo and C_GuildInfo.RemoveFromGuild and m and m.guid then return pcall(C_GuildInfo.RemoveFromGuild, m.guid) end
  return call("GuildUninvite", full or Util.LinkName(name))
end

function Officer:CanEditPublicNote()
  local fn = _G.CanEditPublicNote
  if fn then return select(2, pcall(fn)) and true or false end
  local off = C_GuildInfo and C_GuildInfo.IsGuildOfficer
  return off and select(2, pcall(off)) and true or false
end
function Officer:CanEditOfficerNote()
  local fn = (C_GuildInfo and C_GuildInfo.CanEditOfficerNote) or _G.CanEditOfficerNote
  return fn and select(2, pcall(fn)) and true or false
end

function Officer:SetNote(name, text, officer)
  local m = HSQ.Members:Get(name)
  if C_GuildInfo and C_GuildInfo.SetNote and m and m.guid then
    return pcall(C_GuildInfo.SetNote, m.guid, text or "", not officer)
  end
  local i = rosterIndex(name)
  if not i then return false, "not found" end
  return call(officer and "GuildRosterSetOfficerNote" or "GuildRosterSetPublicNote", i, text or "")
end

-- May my rank invite players to the guild? (The game's own answer.)
function Officer:CanGuildInvite()
  local fn = _G.CanGuildInvite
  if type(fn) ~= "function" then return false end
  local ok, can = pcall(fn)
  return ok and not Util.IsSecret(can) and can == true
end

-- Invite somebody from a click: to my group, or to the guild (toGuild). The
-- same calls the game's own Invite buttons make; the name goes out in the link
-- form ("Neo-Andersons"). Returns true when the game was asked. Only where the
-- game has no such call is the command put in the chat box for the player to send.
function Officer:Invite(name, toGuild)
  local full = Util.TypedName(name)
  if not full or full == "" then return false end
  local to = Util.LinkName(full)
  if type(to) ~= "string" or to == "" then return false end
  if toGuild then
    local G = _G.C_GuildInfo
    if type(G) == "table" and type(G.Invite) == "function" then return (pcall(G.Invite, to)) end
    if type(_G.GuildInvite) == "function" then return (pcall(_G.GuildInvite, to)) end
  else
    if HSQ.Members and full == HSQ.Members.me then return false end
    local P = _G.C_PartyInfo
    if type(P) == "table" and type(P.InviteUnit) == "function" then
      if type(P.CanInvite) == "function" then
        local ok, can = pcall(P.CanInvite)
        if ok and not Util.IsSecret(can) and can == false then
          HSQ:Print(L["Only the group leader can invite"])
          return false
        end
      end
      return (pcall(P.InviteUnit, to))
    end
    if type(_G.InviteUnit) == "function" then return (pcall(_G.InviteUnit, to)) end
  end
  Util.OpenChat((toGuild and "/ginvite " or "/invite ") .. to)
  return false
end

-- Several actions with a preview: run them one per short step.
function Officer:Bulk(action, names, done)
  local i = 0
  local function step()
    i = i + 1
    local name = names[i]
    if not name then if done then done() end return end
    if action == "promote" then self:Promote(name) elseif action == "demote" then self:Demote(name)
    elseif action == "remove" then self:Remove(name) end
    HSQ.DB.char.officerLog = HSQ.DB.char.officerLog or {}
    table.insert(HSQ.DB.char.officerLog, 1, { t = Util.Now(), action = action, name = name })
    C_Timer.After(0.4, step)
  end
  step()
end
