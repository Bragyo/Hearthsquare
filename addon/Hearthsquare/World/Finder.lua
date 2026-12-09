-- Adventurers' Gate: the group finder board, Today's Plans, wishlists (with
-- shareable list codes and the guild list library), matching and best runs.
-- Loot sources come from the drops the guild actually sees (the game's dungeon
-- journal is empty on WoW: Forever), never from websites.
local _, HSQ = ...
local Finder = HSQ:NewModule("Finder")
local Ledger, Util, L, Items = HSQ.Ledger, HSQ.Util, HSQ.L, HSQ.Items

Finder.ACTIVITIES = { "dungeon", "raid", "quest", "craft", "pvp", "level" }
Finder.ACTIVITY_LABEL = { dungeon = "Dungeon", raid = "Raid", quest = "Questing", craft = "Crafting", pvp = "PvP", level = "Leveling" }
Finder.TIMES = { "now", "afternoon", "evening", "late" }
Finder.TIME_LABEL = { now = "Right now", afternoon = "This afternoon", evening = "This evening", late = "Late tonight" }

local function today() return math.floor(Util.Now() / 86400) end

local function okText(s, n) return s == nil or (type(s) == "string" and #s <= n) end
Ledger:RegisterKind("plan", {
  right = "self",
  validate = function(d, author)
    if type(d) ~= "table" or d.name ~= author or type(d.day) ~= "number" or type(d.acts) ~= "table" or #d.acts > 6 then return false end
    for _, a in ipairs(d.acts) do if type(a) ~= "table" or not Finder.ACTIVITY_LABEL[a.kind] or not okText(a.what, 60) then return false end end
    return true
  end,
})
Ledger:RegisterKind("wish", {
  right = "self",
  validate = function(d, author)
    if type(d) ~= "table" or d.name ~= author or type(d.list) ~= "table" or #d.list > 60 then return false end
    for _, w in ipairs(d.list) do if type(w) ~= "table" or type(w.id) ~= "number" or not okText(w.src, 60) then return false end end
    return true
  end,
})
Ledger:RegisterKind("drops", {
  right = "self",
  validate = function(d, author) return type(d) == "table" and d.by == author and type(d.zone) == "string" and #d.zone <= 60 and okText(d.boss, 60) and type(d.items) == "table" and #d.items <= 60 end,
})
Ledger:RegisterKind("wishlib", {
  right = "self",
  validate = function(d, author)
    return type(d) == "table" and d.by == author and type(d.id) == "string" and (d.deleted or (type(d.title) == "string" and #d.title <= 60 and type(d.items) == "table" and #d.items <= 60))
  end,
})

---------------------------------------------------------------------------
-- Today's Plans
---------------------------------------------------------------------------
-- With "Share my plans" off, my plans stay on this computer: nothing is written
-- to the guild's records, and anything written earlier today is withdrawn.
function Finder:SetPlans(acts, role)
  local me = HSQ.Members.me
  if not HSQ.Privacy:Allows("plans") then
    HSQ.DB.char.privatePlan = { day = today(), acts = acts, role = role }
    local e = Ledger:Latest("plan", "name")[me]
    if e and e.d.day == today() and type(e.d.acts) == "table" and next(e.d.acts) ~= nil then
      Ledger:Add("plan", { name = me, day = today(), acts = {}, role = role })
    end
    HSQ:Fire("LEDGER_CHANGED")
    return true
  end
  HSQ.DB.char.privatePlan = nil
  return Ledger:Add("plan", { name = me, day = today(), acts = acts, role = role })
end

-- Today's plans by everyone: name -> { acts, role }. Members who keep their
-- plans private are left out; my own private plan is shown to me alone.
function Finder:Plans()
  local out = {}
  local me = HSQ.Members.me
  for name, e in pairs(Ledger:Latest("plan", "name")) do
    if e.d.day == today() and (name == me or not HSQ.Privacy:Asked(name, "plans")) then
      out[name] = { acts = e.d.acts, role = e.d.role }
    end
  end
  local mine = HSQ.DB.char and HSQ.DB.char.privatePlan
  if me and mine and mine.day == today() and not HSQ.Privacy:Allows("plans") then
    out[me] = { acts = mine.acts, role = mine.role }
  end
  return out
end

---------------------------------------------------------------------------
-- Wishlists
---------------------------------------------------------------------------
-- A wishlist. Members who keep theirs private have none as far as anyone else
-- can tell; my own private list lives on this computer only.
function Finder:Wishlist(name)
  local me = HSQ.Members.me
  name = name or me
  if name == me then
    if not HSQ.Privacy:Allows("wishlists") then return Util.DeepCopy(HSQ.DB.char.privateWish or {}) end
  elseif HSQ.Privacy:Asked(name, "wishlists") then
    return {}
  end
  local e = Ledger:Latest("wish", "name")[name]
  return e and Util.DeepCopy(e.d.list) or {}
end

function Finder:SaveWishlist(list)
  local clean = {}
  for i, w in ipairs(list) do
    if i > 60 then break end
    clean[#clean + 1] = { id = w.id, src = w.src, rank = i }
  end
  local me = HSQ.Members.me
  if not HSQ.Privacy:Allows("wishlists") then
    HSQ.DB.char.privateWish = clean
    local e = Ledger:Latest("wish", "name")[me]
    if e and type(e.d.list) == "table" and #e.d.list > 0 then Ledger:Add("wish", { name = me, list = {} }) end
    HSQ:Fire("LEDGER_CHANGED")
    return true
  end
  HSQ.DB.char.privateWish = nil
  return Ledger:Add("wish", { name = me, list = clean })
end

-- Switching sharing off moves what I had shared onto this computer and withdraws
-- it from the guild; switching it on shares what I kept here.
function Finder:FollowPrivacy(category)
  local me = HSQ.Members.me
  if not me or not HSQ.DB:GuildKey() then return end
  if category == "wishlists" then
    if HSQ.Privacy:Allows("wishlists") then
      local kept = HSQ.DB.char.privateWish
      if kept and #kept > 0 then self:SaveWishlist(kept) end
    else
      local e = Ledger:Latest("wish", "name")[me]
      if e and type(e.d.list) == "table" and #e.d.list > 0 then self:SaveWishlist(Util.DeepCopy(e.d.list)) end
    end
  elseif category == "plans" then
    if HSQ.Privacy:Allows("plans") then
      local kept = HSQ.DB.char.privatePlan
      if kept and kept.day == today() then self:SetPlans(kept.acts, kept.role) end
    else
      local e = Ledger:Latest("plan", "name")[me]
      if e and e.d.day == today() and type(e.d.acts) == "table" and next(e.d.acts) ~= nil then self:SetPlans(e.d.acts, e.d.role) end
    end
  end
end
HSQ:On("SETTING_CHANGED", function(key)
  if key == "share.plans" then Finder:FollowPrivacy("plans")
  elseif key == "share.wishlists" then Finder:FollowPrivacy("wishlists") end
end)
HSQ:On("PRIVACY_CONFIRMED", function() Finder:FollowPrivacy("plans"); Finder:FollowPrivacy("wishlists") end)

function Finder:AddWish(link, src)
  local id = Items.IdFromLink(link)
  if not id then return nil, L["Shift-click an item."] end
  local list = self:Wishlist()
  for _, w in ipairs(list) do if w.id == id then return nil, L["Already on your Wishlist."] end end
  list[#list + 1] = { id = id, src = src or self:SourceOf(id) }
  return self:SaveWishlist(list)
end

function Finder:IsWished(id, name)
  -- my own list may be kept on this computer only (wishlists not shared)
  for _, w in ipairs(self:Wishlist(name)) do if w.id == id then return true end end
  return false
end

function Finder:RemoveWish(id)
  local list = self:Wishlist()
  for i = #list, 1, -1 do if list[i].id == id then table.remove(list, i) end end
  return self:SaveWishlist(list)
end

-- Tick items off when you loot them.
function Finder:OnLoot(text)
  if type(text) ~= "string" or Util.IsSecret(text) then return end
  if not Util.NamesMe(text) and not text:find("^You ") then return end
  local links = Items.LinksIn(text)
  if #links == 0 then return end
  local list, changed = self:Wishlist(), false
  for _, link in ipairs(links) do
    local id = Items.IdFromLink(link)
    for i = #list, 1, -1 do
      if list[i].id == id then
        table.remove(list, i)
        changed = true
        if HSQ.Notify then HSQ.Notify:Show({ title = L["Wishlist item looted!"], text = link }) end
        HSQ:Fire("WISH_LOOTED", id, link) -- (Guild/MilestoneWatch.lua tells the guild, if I share that)
      end
    end
  end
  if changed then self:SaveWishlist(list) end
end

-- Who wants this item: list of names.
function Finder:Wanters(id)
  local out = {}
  for name, e in pairs(Ledger:Latest("wish", "name")) do
    for _, w in ipairs(e.d.list) do if w.id == id then out[#out + 1] = name end end
  end
  table.sort(out)
  return out
end

---------------------------------------------------------------------------
-- Drops the guild has seen: zone -> {item ids}
---------------------------------------------------------------------------
Finder.seenThisRun = {}

function Finder:RecordDrop(text)
  if not IsInInstance() or type(text) ~= "string" or Util.IsSecret(text) then return end
  local zone = GetRealZoneText and GetRealZoneText()
  if type(zone) ~= "string" or zone == "" then return end
  local boss = HSQ.Atlas and HSQ.Atlas:BossNow() or ""
  local key = zone .. "@" .. boss
  local raid = select(2, IsInInstance()) == "raid"
  local map = GetInstanceInfo and select(8, GetInstanceInfo())
  if type(map) ~= "number" or Util.IsSecret(map) then map = nil end
  for _, link in ipairs(Items.LinksIn(text)) do
    local d = Items.Describe(link)
    if d.id and (d.quality or 0) >= 2 then
      local run = self.seenThisRun[key]
      if not run then run = { zone = zone, boss = boss ~= "" and boss or nil, raid = raid or nil, map = map, ids = {} }; self.seenThisRun[key] = run end
      run.ids[d.id] = true
    end
  end
end

function Finder:FlushDrops()
  for _, run in pairs(self.seenThisRun) do
    local known = self:DropsIn(run.zone)
    local new = {}
    for id in pairs(run.ids) do if not known[id] then new[#new + 1] = id end end
    table.sort(new)
    if #new > 0 and HSQ.DB:GuildKey() then
      for i = 1, #new, 60 do
        local chunk = {}
        for j = i, math.min(i + 59, #new) do chunk[#chunk + 1] = new[j] end
        Ledger:Add("drops", { by = HSQ.Members.me, zone = run.zone, boss = run.boss, raid = run.raid, map = run.map, items = chunk })
      end
    end
  end
  self.seenThisRun = {}
end

function Finder:DropsIn(zone)
  local set = {}
  for _, e in ipairs(Ledger:Entries("drops")) do
    if e.d.zone == zone then for _, id in ipairs(e.d.items) do set[id] = true end end
  end
  return set
end

function Finder:Zones()
  local zones = {}
  for _, e in ipairs(Ledger:Entries("drops")) do zones[e.d.zone] = true end
  local out = {}
  for z in pairs(zones) do out[#out + 1] = z end
  table.sort(out)
  return out
end

function Finder:SourceOf(id)
  local inst = HSQ.Atlas and HSQ.Atlas:SourceOf(id)
  if inst then return inst end
  for _, e in ipairs(Ledger:Entries("drops")) do
    for _, x in ipairs(e.d.items) do if x == id then return e.d.zone end end
  end
end

---------------------------------------------------------------------------
-- Matching and best runs
---------------------------------------------------------------------------
-- For each of my planned activities: who else plans it, who wants loot there, who fills a missing role.
function Finder:Matches()
  local me = HSQ.Members.me
  local plans = self:Plans()
  local mine = plans[me]
  local out = {}
  if not mine then return out end
  for _, act in ipairs(mine.acts) do
    local what = (act.what or ""):lower()
    local m = { act = act, together = {}, wanters = {}, roles = {} }
    for name, p in pairs(plans) do
      if name ~= me then
        for _, a in ipairs(p.acts) do
          if a.kind == act.kind and (what == "" or (a.what or ""):lower() == what) then
            m.together[#m.together + 1] = name
            if p.role then m.roles[p.role] = m.roles[p.role] or {}; table.insert(m.roles[p.role], name) end
          end
        end
      end
    end
    if act.what then
      local drops = self:DropsIn(act.what)
      for name, e in pairs(Ledger:Latest("wish", "name")) do
        if name ~= me then
          local n = 0
          for _, w in ipairs(e.d.list) do if drops[w.id] or (w.src and w.src:lower() == what) then n = n + 1 end end
          if n > 0 then m.wanters[#m.wanters + 1] = { name = name, count = n } end
        end
      end
    end
    table.sort(m.together)
    table.sort(m.wanters, function(a, b) return a.count > b.count end)
    out[#out + 1] = m
  end
  return out
end

-- Zones with the most items I still want, and who else wants things there.
function Finder:BestRuns()
  local mine = self:Wishlist()
  local byZone = {}
  for _, w in ipairs(mine) do
    local zone = w.src or self:SourceOf(w.id)
    if zone then byZone[zone] = (byZone[zone] or 0) + 1 end
  end
  local out = {}
  for zone, n in pairs(byZone) do
    local others = {}
    local drops = self:DropsIn(zone)
    for name, e in pairs(Ledger:Latest("wish", "name")) do
      if name ~= HSQ.Members.me then
        for _, w in ipairs(e.d.list) do if drops[w.id] or w.src == zone then others[name] = true end end
      end
    end
    local names = {}
    for nm in pairs(others) do names[#names + 1] = nm end
    table.sort(names)
    out[#out + 1] = { zone = zone, count = n, others = names }
  end
  table.sort(out, function(a, b) return a.count > b.count end)
  return out
end

---------------------------------------------------------------------------
-- List codes and the guild list library
---------------------------------------------------------------------------
function Finder.ExportCode(title, list)
  local ids = {}
  for _, w in ipairs(list) do ids[#ids + 1] = w.id end
  return "HSQW1:" .. HSQ.Encode.ToBase64(HSQ.Encode.Serialize({ t = title, i = ids }))
end

function Finder.ImportCode(code)
  local body = type(code) == "string" and code:match("^%s*HSQW1:(%S+)%s*$")
  local raw = body and HSQ.Encode.FromBase64(body)
  local data = raw and HSQ.Encode.Deserialize(raw)
  if type(data) ~= "table" or type(data.i) ~= "table" then return nil end
  local out = {}
  for _, id in ipairs(data.i) do if type(id) == "number" and #out < 60 then out[#out + 1] = { id = id } end end
  return out, type(data.t) == "string" and data.t:sub(1, 60) or nil
end

-- items = the item numbers to publish (my wishlist when left out)
function Finder:Publish(title, class, spec, items)
  local ids = {}
  for _, w in ipairs(items or self:Wishlist()) do
    if #ids < 60 then ids[#ids + 1] = type(w) == "table" and w.id or w end
  end
  return Ledger:Add("wishlib", { id = Util.NewId("l"), by = HSQ.Members.me, title = title, class = class, spec = spec, items = ids })
end

function Finder:Library()
  local out = {}
  -- A list's id belongs to whoever published it first: a record with the same
  -- id from anybody else changes (and deletes) nothing.
  local owner, latest = {}, {}
  for _, e in ipairs(Ledger:Entries("wishlib")) do
    local id = e.d.id
    if owner[id] == nil then owner[id] = e.d.by end
    if owner[id] == e.d.by then latest[id] = e end
  end
  for _, e in pairs(latest) do
    if not e.d.deleted then out[#out + 1] = Util.DeepCopy(e.d) end
  end
  table.sort(out, function(a, b) return (a.title or "") < (b.title or "") end)
  return out
end

function Finder:UseList(items)
  local list = {}
  for _, id in ipairs(items) do list[#list + 1] = { id = type(id) == "table" and id.id or id, src = self:SourceOf(type(id) == "table" and id.id or id) } end
  return self:SaveWishlist(list)
end

---------------------------------------------------------------------------
-- Group finder board (short-lived posts, not stored)
---------------------------------------------------------------------------
Finder.posts = {} -- id -> { id, by, what, need = {tank, heal, dps}, note, t, joins = {} }
local POST_LIFE = 3600

function Finder:Post(what, need, note)
  local post = { id = Util.NewId("g"), by = HSQ.Members.me, what = what, need = need or {}, note = note, t = Util.Now(), joins = {} }
  self.posts[post.id] = post
  if IsInGuild() then HSQ.Comm:Send("LF", post, "GUILD", nil, "NORMAL") end
  for _, f in ipairs(HSQ.Friends:WithAddon()) do
    if f.via == "bn" and HSQ.Comm.bnIds[f.name] then HSQ.Comm:SendBN("LF", post, HSQ.Comm.bnIds[f.name]) end
  end
  HSQ:Fire("FINDER_CHANGED")
  return post
end

function Finder:Close(id)
  self.posts[id] = nil
  if IsInGuild() then HSQ.Comm:Send("LX", { id = id }, "GUILD", nil, "NORMAL") end
  HSQ:Fire("FINDER_CHANGED")
end

function Finder:Join(post, role)
  if post.by == HSQ.Members.me then return end
  HSQ.Comm:Reply("LJ", { id = post.id, role = role }, post.by, HSQ.Comm.bnIds[post.by] and "BN" or nil)
  HSQ:Print(string.format(L["Asked %s to invite you."], post.by))
end

function Finder:Posts()
  local out, now = {}, Util.Now()
  for id, p in pairs(self.posts) do
    if now - p.t > POST_LIFE then self.posts[id] = nil else out[#out + 1] = p end
  end
  table.sort(out, function(a, b) return a.t > b.t end)
  return out
end

local MAX_POSTS, MAX_POSTS_EACH, MAX_JOINS = 200, 5, 40

-- What a post says it needs: a few roles with small counts (or flags), nothing else.
local function cleanNeed(need)
  local out = {}
  if type(need) ~= "table" then return out end
  local n = 0
  for role, v in pairs(need) do
    n = n + 1
    if n > 8 then break end
    if type(role) == "string" and #role <= 12 then
      if type(v) == "number" and v == v then out[role] = math.floor(math.max(0, math.min(40, v)))
      elseif type(v) == "boolean" then out[role] = v end
    elseif type(role) == "number" and type(v) == "string" and #v <= 12 then
      out[#out + 1] = v
    end
  end
  return out
end

function Finder:OnEnable()
  HSQ.Comm:Register("LF", function(d, sender, channel)
    if type(d) ~= "table" or type(d.id) ~= "string" or #d.id > 40 or type(d.what) ~= "string" then return end
    -- from the guild (members only) or a Battle.net friend: never a stranger's whisper
    if not ((channel == "GUILD" and HSQ.Members:Has(sender)) or channel == "BN") then return end
    local old = Finder.posts[d.id]
    -- an id belongs to its first author: nobody else can replace that post
    if old and old.by ~= sender then return end
    if not old then
      local total, theirs = 0, 0
      for _, p in pairs(Finder.posts) do
        total = total + 1
        if p.by == sender then theirs = theirs + 1 end
      end
      if total >= MAX_POSTS or theirs >= MAX_POSTS_EACH then
        Finder:Posts() -- drops the ones past their hour; this one waits for the next time it is sent
        return
      end
    end
    Finder.posts[d.id] = { id = d.id, by = sender, what = d.what:sub(1, 60), need = cleanNeed(d.need),
      note = type(d.note) == "string" and d.note:sub(1, 80) or nil, t = Util.Now(), joins = old and old.joins or {} }
    HSQ:Fire("FINDER_CHANGED")
  end)
  HSQ.Comm:Register("LX", function(d, sender)
    if type(d) == "table" and Finder.posts[d.id] and Finder.posts[d.id].by == sender then Finder.posts[d.id] = nil; HSQ:Fire("FINDER_CHANGED") end
  end)
  HSQ.Comm:Register("LJ", function(d, sender)
    local p = type(d) == "table" and Finder.posts[d.id]
    if not p or p.by ~= HSQ.Members.me then return end
    if d.role ~= nil and (type(d.role) ~= "string" or #d.role > 12) then return end
    if p.joins[sender] == nil and Util.Count(p.joins) >= MAX_JOINS then return end
    p.joins[sender] = d.role or "any"
    if HSQ.Notify then
      HSQ.Notify:Show({ title = L["Someone wants to join"], text = string.format(L["%s (%s) for %s. Click to invite."], sender, L[HSQ.Events.ROLE_LABEL[d.role] or "any role"], p.what),
        onClick = function() HSQ.Officer:Invite(sender, false) end })
    end
    HSQ:Fire("FINDER_CHANGED")
  end)
  HSQ:OnWoW("CHAT_MSG_LOOT", function(text) Finder:RecordDrop(text); Finder:OnLoot(text) end)
  HSQ:OnWoW("PLAYER_ENTERING_WORLD", function() if not IsInInstance() then Finder:FlushDrops() end end)
end
