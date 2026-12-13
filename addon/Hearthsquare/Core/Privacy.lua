-- Privacy Ledger: players choose, per category, what Hearthsquare shares about them.
--
-- Two halves:
--   * My side. Features ask Privacy:Allows(category) before sending anything
--     personal, so a switched-off category never leaves my computer.
--   * Everyone else's side. My choices are also published as a privacy request
--     (a small record in the guild's ledger, written by me alone). Every other
--     Hearthsquare then refuses that kind of data about me from any source
--     (a guildmate's copy, or reading me when I stand nearby), deletes what it
--     already had, and shows "asked to keep this private" instead.
local _, HSQ = ...
local Privacy = HSQ:NewModule("Privacy")
local Settings, Ledger, L = HSQ.Settings, HSQ.Ledger, HSQ.L

Privacy.CATEGORIES = {
  { id = "gear", label = "Share my gear", help = "Lets guildmates see your equipped gear on your character page, even when you're not nearby.",
    short = L["Gear"], what = L["The items you wear, on your character page"] },
  { id = "stats", label = "Share my statistics and titles", help = "Lets your game statistics (kills, deaths, quests, gold) count in the guild's records and earn you titles.",
    short = L["Statistics and titles"], what = L["Your game statistics, for guild records and titles"] },
  { id = "reputation", label = "Share my reputations", help = "Lets guildmates see how you stand with the game's factions in the Hall of Legends.",
    short = L["Reputations"], what = L["How you stand with the game's factions"] },
  { id = "professions", label = "Share my professions", help = "Lets guildmates see your professions, recipes and cooldowns.",
    short = L["Professions"], what = L["Your professions, recipes and cooldowns"] },
  { id = "location", label = "Share my map location", help = "Lets guildmates see where you are on the guild map (never inside instances).",
    short = L["Map location"], what = L["Where you are on the guild map"] },
  { id = "activity", label = "Share my activity", help = "Lets guildmates see when you were last online and what you're doing (zone, dungeon).",
    short = L["Activity"], what = L["When you were last online and what you're doing"] },
  { id = "plans", label = "Share my plans for today", help = "Lets guildmates see your plans for today so they can join you.",
    short = L["Plans for today"], what = L["Your plans for today, so guildmates can join you"] },
  { id = "quests", label = "Share my dungeon quests", help = "Lets guildmates see which dungeon and raid quests you are on and how far along you are.",
    short = L["Dungeon quests"], what = L["Your dungeon and raid quests and your progress"] },
  { id = "wishlists", label = "Share my Wishlist", help = "Lets guildmates see which items you're hoping for, to match runs and loot.",
    short = L["Wishlists"], what = L["The items you're hoping for"] },
  { id = "supplies", label = "Share my raid supplies", help = "Lets officers and Consumable Managers see how many of each checklist item you carry, never your whole bags.",
    short = L["Raid supplies"], what = L["How many of each raid checklist item you carry"] },
  { id = "flowers", label = "Name me when I supply the guild", help = "Lets guildmates see your name beside what you gave to the guild bank and the raid. Switched off, you are shown as a guildmate, you are on no board, and thanks still reach you.",
    short = L["Flowers"], what = L["Your name beside what you supplied to the guild"] },
  { id = "page", label = "Share my social page", help = "Lets others download your social page. Who may see it is set on the page itself.",
    short = L["Social page"], what = L["The page you write about yourself"] },
  -- own = true: a switch of this computer only, never named in a privacy record (below)
  { id = "talents", own = true, label = "Share my talents", help = "Lets everybody who may see your character page see the talents of the build you play.",
    short = L["Talents"], what = L["The talents of the build you play"] },
}
-- The categories a privacy record may name. Every Hearthsquare re-checks every record,
-- and a version that does not know a category refuses the record that names it: so a
-- category added after 1.0.9 (own = true) stays out of the records. It needs no record
-- either when only its owner's own Hearthsquare ever sends the data (Guild/Talents.lua).
local KNOWN, EVERY = {}, {}
local RECORDED = 0
for _, c in ipairs(Privacy.CATEGORIES) do
  EVERY[c.id] = c
  if not c.own then KNOWN[c.id] = c; RECORDED = RECORDED + 1 end
end
Privacy.RECORDED = RECORDED

for _, c in ipairs(Privacy.CATEGORIES) do
  Settings:Define({
    key = "share." .. c.id, category = "privacy", scope = "char", default = true,
    label = c.label, help = c.help,
  })
end

-- A member's privacy request: the categories they keep private. Only the member
-- can write their own.
Ledger:RegisterKind("privacy", {
  right = "self",
  validate = function(d, author)
    if type(d) ~= "table" or d.name ~= author or type(d.off) ~= "table" then return false end
    if #d.off > RECORDED then return false end
    for _, id in ipairs(d.off) do if not KNOWN[id] then return false end end
    return true
  end,
})

---------------------------------------------------------------------------
-- My side
---------------------------------------------------------------------------
-- Nothing personal is shared until the player has seen the list and confirmed
-- their choices (the welcome wizard does this; so does saving the Privacy page).
function Privacy:Chosen()
  if _G.HSQ_ASSUME_CONSENT then return true end -- offline tests
  local char = HSQ.DB and HSQ.DB.char
  return char ~= nil and char.privacyChosen == true
end

-- The player confirms their choices: sharing starts, and the request goes out.
function Privacy:Confirm()
  if HSQ.DB and HSQ.DB.char then HSQ.DB.char.privacyChosen = true end
  self:Publish(true)
  HSQ:Fire("PRIVACY_CONFIRMED")
  HSQ:Fire("PRIVACY_CHANGED")
end

function Privacy:Allows(category)
  return self:Chosen() and Settings:Get("share." .. category) ~= false
end

-- The switch itself, whether or not the choices are confirmed yet (for the wizard and settings).
function Privacy:Wants(category)
  return Settings:Get("share." .. category) ~= false
end

-- The categories I keep private, sorted.
function Privacy:OffList()
  local off = {}
  for _, c in ipairs(self.CATEGORIES) do if not c.own and not self:Wants(c.id) then off[#off + 1] = c.id end end
  table.sort(off)
  return off
end

-- Publish my request to the guild if it changed. Returns true when a record was written.
-- first = the player just confirmed their choices: a first record is then
-- written even for "share everything" (it is a choice, and one of the first
-- steps that earn Crowns). Without it nothing is written for a member who
-- shares everything, so a login never adds a record by itself.
function Privacy:Publish(first)
  local me = HSQ.Members.me
  if not me or not HSQ.DB:GuildKey() or not self:Chosen() then return false end
  local mine = self:OffList()
  local e = Ledger:Latest("privacy", "name")[me]
  local old = e and e.d.off or {}
  if (e or not first) and table.concat(mine, ",") == table.concat(old, ",") then return false end
  return Ledger:Add("privacy", { name = me, off = mine }) and true or false
end

---------------------------------------------------------------------------
-- Everyone else's side
---------------------------------------------------------------------------
-- name -> { category = true } for every member who asked for privacy.
function Privacy:Requests()
  if self.cache and self.cacheVersion == Ledger.version then return self.cache end
  local out = {}
  for name, e in pairs(Ledger:Latest("privacy", "name")) do
    local set
    for _, id in ipairs(e.d.off) do set = set or {}; set[id] = true end
    if set then out[name] = set end
  end
  self.cache, self.cacheVersion = out, Ledger.version
  return out
end

-- Did this member ask to keep this category private? (For me: my own switch.)
function Privacy:Asked(name, category)
  if name == HSQ.Members.me then return not self:Allows(category) end
  local set = name and self:Requests()[name]
  return set ~= nil and set[category] == true
end

-- The line shown where the data would have been.
function Privacy:Notice(name, category)
  local c = EVERY[category]
  return string.format(L["%s asked to keep this private: %s."], name, c and c.short or category)
end

-- What each category's copies live in. A module registers how to forget a
-- member's data: Privacy:OnForget("gear", function(name) ... end)
local forgetters = {}
function Privacy:OnForget(category, fn)
  forgetters[category] = forgetters[category] or {}
  table.insert(forgetters[category], fn)
end

-- Delete everything this computer holds that a member asked to keep private.
function Privacy:Purge()
  local n = 0
  for name, set in pairs(self:Requests()) do
    if name ~= HSQ.Members.me then
      for category in pairs(set) do
        for _, fn in ipairs(forgetters[category] or {}) do
          if HSQ.SafeCall(fn, name) then n = n + 1 end
        end
      end
    end
  end
  return n
end

function Privacy:OnEnable()
  -- my request follows my switches (a moment later, so a burst of clicks is one record)
  local pending = false
  local function soon(delay)
    if pending then return end
    pending = true
    C_Timer.After(delay, function() pending = false; Privacy:Publish() end)
  end
  -- the check after login waits its own turn, so it never delays a change made by hand
  local function atLogin(delay)
    C_Timer.After(delay, function() Privacy:Publish() end)
  end
  HSQ:On("SETTING_CHANGED", function(key)
    if type(key) == "string" and key:sub(1, 6) == "share." and not Privacy:Chosen() then
      -- flipping a sharing switch by hand (the Settings page) is making the choice
      if HSQ.DB and HSQ.DB.char then HSQ.DB.char.privacyChosen = true end
      HSQ:Fire("PRIVACY_CONFIRMED")
    end
    if key == "*" or (type(key) == "string" and key:sub(1, 6) == "share.") then soon(2) end
  end)
  local started = false
  HSQ:On("ROSTER_UPDATED", function()
    if started or not HSQ.DB:GuildKey() then return end
    started = true
    atLogin(HSQ.Util.Jitter(10, 20))
  end)
  -- other members' requests: honour them as soon as they arrive
  local last
  HSQ:On("LEDGER_CHANGED", function()
    Privacy.cache = nil
    local requests = Privacy:Requests()
    local stamp = {}
    for name, set in pairs(requests) do
      local ids = {}
      for id in pairs(set) do ids[#ids + 1] = id end
      table.sort(ids)
      stamp[#stamp + 1] = name .. ":" .. table.concat(ids, ",")
    end
    table.sort(stamp)
    stamp = table.concat(stamp, ";")
    if stamp ~= last then
      last = stamp
      Privacy:Purge()
      HSQ:Fire("PRIVACY_CHANGED")
    end
  end)
end
