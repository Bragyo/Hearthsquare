-- Raid teams: each with its own roster, leaders, loot charter and Warmarks.
-- Small guilds see one automatic team ("Main raid") with everyone in it.
local _, HSQ = ...
local Teams = HSQ:NewModule("Teams")
local Ledger, L, Util = HSQ.Ledger, HSQ.L, HSQ.Util

Teams.DEFAULT_ID = "main"
-- The roles a team's organisers may give a member (the Be Prepared roles).
Teams.ROLES = { tank = true, healer = true, melee = true, caster = true, ranged = true }
Teams.MAX_ROLES = 400

local function validTeam(d)
  if type(d) ~= "table" or type(d.id) ~= "string" or #d.id > 24 then return false end
  if d.deleted then return true end
  if type(d.name) ~= "string" or #d.name > 40 then return false end
  if d.members ~= nil and type(d.members) ~= "table" then return false end
  if d.leaders ~= nil and type(d.leaders) ~= "table" then return false end
  -- roles: a member's name and one of the five role words, nothing else
  if d.roles ~= nil then
    if type(d.roles) ~= "table" then return false end
    local n = 0
    for name, role in pairs(d.roles) do
      n = n + 1
      if n > Teams.MAX_ROLES or type(name) ~= "string" or name == "" or #name > Util.NAME_MAX then return false end
      if type(role) ~= "string" or not Teams.ROLES[role] then return false end
    end
  end
  return true
end
Teams.Valid = validTeam

Ledger:RegisterKind("team", {
  right = "events.manage",
  validate = validTeam,
  -- a team's leaders may edit their own team (but not delete it)
  allow = function(author, d) return not d.deleted and Teams:IsLeader(d.id, author) end,
})

local function defaultTeam()
  return { id = Teams.DEFAULT_ID, name = L["Main raid"], leaders = {}, charter = "bundle:sr_wm", virtual = true }
end

-- All teams (latest version of each), sorted by name.
function Teams:All()
  local out = {}
  for _, e in pairs(Ledger:Latest("team", "id")) do
    if not e.d.deleted then out[#out + 1] = e.d end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  if #out == 0 then out[1] = defaultTeam() end
  return out
end

function Teams:Get(id)
  for _, t in ipairs(self:All()) do if t.id == id then return t end end
  return nil
end

function Teams:IsLeader(teamId, name)
  local e = Ledger:Latest("team", "id")[teamId]
  return e and not e.d.deleted and type(e.d.leaders) == "table" and e.d.leaders[name] == true or false
end

-- May I organise this team (events, raids, roster)?
function Teams:CanManage(teamId)
  return HSQ.Permissions:Can("events.manage") or self:IsLeader(teamId, HSQ.Members.me)
end

-- Member names of a team. A team without a member list includes everyone.
function Teams:Members(teamId)
  local t = self:Get(teamId)
  local out = {}
  if t and type(t.members) == "table" then
    for name in pairs(t.members) do out[#out + 1] = name end
  else
    for _, m in ipairs(HSQ.Members:List()) do out[#out + 1] = m.name end
  end
  table.sort(out)
  return out
end

function Teams:ForPlayer(name)
  local out = {}
  for _, t in ipairs(self:All()) do
    if type(t.members) ~= "table" or t.members[name] then out[#out + 1] = t.id end
  end
  return out
end

-- The role a team's organisers gave this member: in that team, or (with no
-- team named) in the first of the member's teams that names one. Nil when none did.
function Teams:RoleOf(name, teamId)
  if type(name) ~= "string" then return nil end
  for _, t in ipairs(self:All()) do
    if (teamId == nil or t.id == teamId) and type(t.roles) == "table" then
      local role = t.roles[name]
      if type(role) == "string" and Teams.ROLES[role] then return role end
    end
  end
  return nil
end

-- Give a member of a team a role, or take it back (role = nil: their own choice
-- counts again). For those who may organise the team. Returns the new record,
-- or nil and why not.
function Teams:SetRole(teamId, name, role)
  local t = self:Get(teamId)
  if not t then return nil, L["That team is gone."] end
  if not self:CanManage(teamId) then return nil, L["Only officers and the team's raid leaders can set roles."] end
  if type(name) ~= "string" or name == "" then return nil, L["Pick a member first."] end
  if role ~= nil and not Teams.ROLES[role] then return nil, L["That is not a role."] end
  local copy = Util.DeepCopy(t)
  if copy.virtual then copy.id = nil end -- the automatic team becomes a real one, as when it is saved from the page
  local roles = type(copy.roles) == "table" and copy.roles or {}
  if roles[name] == role then return t end
  roles[name] = role
  if role and Util.Count(roles) > Teams.MAX_ROLES then return nil, L["This team has roles for too many members."] end
  copy.roles = next(roles) ~= nil and roles or nil
  local entry, why = self:Save(copy)
  if not entry then return nil, why end
  return type(entry) == "table" and entry.d or copy
end

local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
function Teams.NewId(prefix)
  local t = {}
  for i = 1, 6 do local d = math.random(1, 36); t[i] = B36:sub(d, d) end
  return (prefix or "t") .. table.concat(t)
end

function Teams:Save(team)
  team.id = team.id or Teams.NewId("t")
  team.virtual = nil
  return Ledger:Add("team", team)
end

function Teams:Delete(id)
  return Ledger:Add("team", { id = id, deleted = true })
end

-- The team the player most likely means (their only team, else the first).
function Teams:Default()
  local mine = self:ForPlayer(HSQ.Members.me)
  return mine[1] or self:All()[1].id
end

Util.NewId = Teams.NewId
