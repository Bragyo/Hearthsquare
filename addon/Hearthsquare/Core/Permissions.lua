-- Who may do what. Rights are given per guild rank by the Guild Master and
-- checked on EVERY client against the real in-game rank, so a modified addon
-- can't push changes to anyone.
local _, HSQ = ...
local Permissions = HSQ:NewModule("Permissions")
local L = HSQ.L

-- Every right Hearthsquare knows. Later phases use these.
Permissions.RIGHTS = {
  { id = "officer.view", label = "See the Officers' Quarters", help = "Open the officer dashboard and officer-only lists." },
  { id = "members.manage", label = "Manage members", help = "Edit notes, trial status and member records." },
  { id = "loot.run", label = "Run loot", help = "Act as loot master: open loot sessions and award items." },
  { id = "loot.council", label = "Vote on the loot council", help = "Vote when an item is decided by the loot council." },
  { id = "points.edit", label = "Edit Warmarks", help = "Award or correct Warmarks by hand." },
  { id = "events.manage", label = "Manage events and raid teams", help = "Create events, edit raid teams and rosters." },
  { id = "news.post", label = "Post news", help = "Write and pin posts on the news board." },
  { id = "store.manage", label = "Run the guild store", help = "Edit store items, prices and Crowns, and fill orders." },
  { id = "supplies.manage", label = "Manage raid supplies", help = "Edit the guild's Be Prepared lists and boss presets, and name Consumable Managers." },
  { id = "town.build", label = "Build the town", help = "Use the Base Builder to decorate the guild's town." },
  { id = "rights.edit", label = "Change rights", help = "Change which ranks have which rights. Only the Guild Master can ever do this." },
}
local KNOWN = {}
for _, r in ipairs(Permissions.RIGHTS) do KNOWN[r.id] = true end

local GM_ONLY = { ["rights.edit"] = true }

-- Out of the box: the Guild Master has everything, the next rank (usually
-- officers) has everything except changing rights, everyone else has nothing.
local function defaultHas(rank, right)
  if rank == 0 then return true end
  if rank == 1 then return not GM_ONLY[right] end
  return false
end

-- The Guild Master's latest rights setup (kept in the ledger), or nil.
function Permissions:Config()
  return self.config
end

function Permissions:RankHas(rank, right)
  if type(rank) ~= "number" then return false end
  if right == "self" then return true end      -- every member may record things about themselves
  if not KNOWN[right] then return false end
  if rank == 0 then return true end          -- the GM always has every right
  if GM_ONLY[right] then return false end     -- nobody else can ever change rights
  local cfg = self.config
  if cfg and cfg[rank] ~= nil then return cfg[rank][right] and true or false end
  return defaultHas(rank, right)
end

-- Does this player (by name) have the right? Unknown players never do.
function Permissions:Has(name, right)
  local rank = HSQ.Members:RankOf(name)
  return self:RankHas(rank, right)
end

-- Do I have the right? Used to show or hide controls.
function Permissions:Can(right)
  return self:RankHas(HSQ.Members:MyRank(), right)
end

-- The ledger calls this when the GM's rights setup changes.
function Permissions:SetConfig(cfg)
  local Encode = HSQ.Encode
  local new = cfg and Encode.Serialize(cfg) or ""
  if new == (self.configText or "") then return end
  self.config, self.configText = cfg, new
  HSQ:Fire("RIGHTS_CHANGED")
end

function Permissions:Label(right)
  for _, r in ipairs(self.RIGHTS) do if r.id == right then return L[r.label] end end
  return right
end
