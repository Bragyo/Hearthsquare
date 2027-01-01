-- Soft reserves for raid loot (the black windows): an item by its plain name, a
-- last minute for players who have none, and the list shared with everyone who
-- has Hearthsquare. The sheet itself, the whispers and the records are
-- Loot/Reserves.lua.
local _, HSQ = ...
local Reserves, L, Util, Items = HSQ.Reserves, HSQ.L, HSQ.Util, HSQ.Items

Reserves.NAME_LEN = 60      -- letters of an item kept by its name alone
Reserves.SHARE_EVERY = 6    -- seconds between two sendings of the list
local MIN_WORD = 3          -- letters a name needs before it is looked up

local function low(s) return HSQ.Atlas and HSQ.Atlas.Low(s) or s:lower() end

local function nameOf(id)
  if not id then return nil end
  local n = HSQ.Atlas and HSQ.Atlas.NameOf(id, true) or nil
  return type(n) == "string" and n ~= "" and n or nil
end

Reserves.NameOf = nameOf

-- One item with two numbers is the same item for a reserve: a dragon head is
-- another number for the Alliance than for the Horde, with the same name.
function Reserves.Same(a, b)
  if a == nil or b == nil then return false end
  if a == b then return true end
  local n = nameOf(a)
  return n ~= nil and n == nameOf(b)
end

-- What a reserve is called on screen.
function Reserves.LabelOf(x)
  if type(x) ~= "table" then return nil end
  return x.name or nameOf(x.id) or Items.BracketText(x.link) or (x.id and string.format(L["Item %d"], x.id)) or nil
end

-- Is this reserve for this item? One kept by name fits when the item is called
-- that, or has all of it in its name.
function Reserves.Is(x, itemId)
  if type(x) ~= "table" or itemId == nil then return false end
  if x.id then return Reserves.Same(x.id, itemId) end
  local n = type(x.name) == "string" and nameOf(itemId)
  if not n then return false end
  local a, b = low(x.name), low(n)
  return a == b or (#a >= 4 and b:find(a, 1, true) ~= nil)
end

-- Who reserved an item: name -> how often (twice when the sheet allows it).
function Reserves:Times(itemId)
  local s, out = self:Sheet(), {}
  for name, list in pairs(s and s.list or {}) do
    for _, x in ipairs(list) do if Reserves.Is(x, itemId) then out[name] = (out[name] or 0) + 1 end end
  end
  return out
end

-- Who may still use a reserve on an item that drops now: name -> how many are left.
-- A reserve is used up by winning the item with it, so a second copy goes to the
-- next reserver; and somebody who left the raid holds nothing up.
-- but = the drop being decided (its own winner is not counted against them).
function Reserves:Due(itemId, but)
  local run, out = HSQ.RaidLoot.run, self:Times(itemId)
  for _, d in pairs(run and run.drops or {}) do
    if d ~= but and d.byRes and d.to and Reserves.Same(d.id, itemId) and (d.state == "won" or d.state == "given") and out[d.to] then
      out[d.to] = out[d.to] > 1 and out[d.to] - 1 or nil
    end
  end
  if not (run and run.practice) then
    for n in pairs(out) do if not self:InRaid(n) then out[n] = nil end end
  end
  return out
end

-- Words to an item: id, link. Not sure which: nil, nil, and the question to ask
-- back. Not known to Hearthsquare: nil and the plain name, which is kept as it is.
function Reserves:Resolve(words)
  if type(words) ~= "string" then return nil end
  words = Util.Trim((words:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""):gsub("[%[%]]", "")))
  if #words < MIN_WORD then return nil, nil, L["Write the item's link or its name after the command."] end
  words = words:sub(1, Reserves.NAME_LEN)
  local Atlas = HSQ.Atlas
  local found, names, n = {}, {}, 0
  local want = low(words)
  local function take(rows)
    for _, r in ipairs(rows) do
      local name = nameOf(r.id)
      if name and not found[r.id] then
        if low(name) == want then return r.id end
        found[r.id], n = true, n + 1
        names[#names + 1] = name
      end
    end
  end
  local exact
  local here = Atlas:Current()
  if here then exact = take(Atlas:Items(here, nil, { text = words, quiet = true })) end
  if not exact and n == 0 then exact = take((Atlas:Search({ text = words, quiet = true }, "raid", 20))) end
  if not exact and n == 0 then exact = take((Atlas:Search({ text = words, quiet = true }, nil, 20))) end
  local id = exact or (n == 1 and next(found)) or nil
  if id then return id, Items.Link(id) or nameOf(id) end
  if n > 1 then
    table.sort(names)
    local more = n > 4 and ", ..." or ""
    return nil, nil, string.format(L["Which one? %s"], table.concat(names, ", ", 1, math.min(n, 4)) .. more)
  end
  return nil, words
end

-- Is this player in my raid? Only a list the game names in full says no.
function Reserves:InRaid(name)
  if not (IsInGroup and IsInGroup()) then return true end
  local here, sure = HSQ.Raids.GroupKnown()
  if not sure then return true end
  for _, n in ipairs(here) do if n == name then return true end end
  return false
end

-- Who in the raid has no reserve yet.
function Reserves:Without()
  local s, out = self:Sheet(), {}
  if not s then return out end
  for _, n in ipairs(HSQ.RaidLoot:Players()) do
    if not s.list[n] or #s.list[n] == 0 then out[#out + 1] = n end
  end
  return out
end

-- For the loot master's window: every player of the raid (and whoever reserved),
-- those without a reserve last. { name, list = { reserve } }
function Reserves:Rows()
  local s, out, seen = self:Sheet(), {}, {}
  if not s then return out, 0 end
  local have = 0
  local function add(n)
    if seen[n] then return end
    seen[n] = true
    local list = s.list[n] or {}
    if #list > 0 then have = have + 1 end
    out[#out + 1] = { name = n, list = list }
  end
  for _, n in ipairs(HSQ.RaidLoot:Players()) do add(n) end
  for n, list in pairs(s.list) do if #list > 0 then add(n) end end
  table.sort(out, function(a, b)
    if (#a.list == 0) ~= (#b.list == 0) then return #a.list > 0 end
    return a.name < b.name
  end)
  return out, have
end

---------------------------------------------------------------------------
-- Opening and closing (the loot master)
---------------------------------------------------------------------------
-- The lines for the raid, each short enough for one chat line.
function Reserves:OpenLines()
  local s = self:Sheet()
  if not s then return {} end
  local out = {
    string.format(L["Soft reserve is OPEN, %s each. Whisper me: !sr and the item link or its name."],
      Util.Plural(s.perPlayer, L["1 item"], L["%d items"])),
    L["!sr info shows yours. !sr cancel takes one back. You can change it until I close."],
  }
  if s.show then out[#out + 1] = L["The whole list is open to everyone with the addon Hearthsquare."] end
  return out
end

function Reserves:SendOpen()
  for _, line in ipairs(self:OpenLines()) do HSQ.RaidLoot:Say(line) end
end

function Reserves:Remind()
  local s = self:Sheet()
  if not s or s.locked then return 0 end
  local list = self:Without()
  for _, n in ipairs(list) do
    if n ~= HSQ.Members.me then HSQ.RaidLoot:Say(L["You have no soft reserve yet. Whisper me: !sr and the item link or its name."], n) end
  end
  return #list
end

-- Close: what is reserved is final. Whoever has none hears it by whisper and gets
-- the last minute (s.grace), which starts when the whisper is out.
function Reserves:CloseLive()
  local s = self:Sheet()
  if not s or not s.live or s.locked then return false end
  s.locked, s.late = true, {}
  local RL = HSQ.RaidLoot
  RL:Say(L["Soft reserve is CLOSED."])
  local n = 0
  if (s.grace or 0) > 0 then
    for _, name in ipairs(self:Without()) do
      if name ~= HSQ.Members.me then
        n = n + 1
        s.late[name] = Util.Now() + s.grace + 120 -- (until the whisper is out: see below)
        RL:Say(string.format(L["Soft reserve closed and you have none yet. You have %s: whisper me !sr and the item, or you are locked out."],
          RL.TimeText(s.grace)), name, function()
          if self:Sheet() == s and s.late then s.late[name] = Util.Now() + s.grace end
          self:WatchLate()
        end)
      end
    end
  end
  if n == 0 then self:Finish() end
  self:Broadcast()
  HSQ:Fire("RESERVES_CHANGED")
  return true, n
end

-- Seconds until the last of them is locked out, or nil.
function Reserves:LateLeft()
  local s = self:Sheet()
  local last
  for name, till in pairs(s and s.locked and s.late or {}) do
    if (not s.list[name] or #s.list[name] < s.perPlayer) and (not last or till > last) then last = till end
  end
  local left = last and last - Util.Now()
  return left and left >= 0 and left or nil
end

local watching
function Reserves:WatchLate()
  if watching then return end
  watching = true
  local function look()
    watching = false
    local s = Reserves:Sheet()
    if not s or not s.live or not s.locked or s.done then return end
    if Reserves:LateLeft() then
      watching = true
      C_Timer.After(1, look)
      return
    end
    Reserves:Finish()
  end
  C_Timer.After(1, look)
end

-- Everybody is locked: the sheet is written for the guild, once, when it is a guild run.
function Reserves:Finish()
  local s = self:Sheet()
  if not s or s.done then return end
  s.done, s.late = true, nil
  self:Lock()
end

-- Open again (closed by mistake, or a second raid the same night).
function Reserves:Reopen()
  local s = self:Sheet()
  if not s or not s.live then return false end
  s.locked, s.late, s.done = false, nil, nil
  self:Broadcast()
  HSQ:Fire("RESERVES_CHANGED")
  return true
end

---------------------------------------------------------------------------
-- The list for everyone with Hearthsquare
---------------------------------------------------------------------------
-- { [name] = { id or "name", ... } }: ids only, the links are made on each PC.
function Reserves.Pack(list)
  local out = {}
  for name, mine in pairs(list) do
    local t = {}
    for _, x in ipairs(mine) do t[#t + 1] = x.id or x.name end
    if #t > 0 then out[name] = t end
  end
  return out
end

function Reserves.Unpack(d)
  if type(d) ~= "table" then return nil end
  local out, n = {}, 0
  for name, mine in pairs(d) do
    n = n + 1
    if n > 60 then break end
    if type(name) == "string" and name ~= "" and #name <= Util.NAME_MAX and type(mine) == "table" then
      local t = {}
      for _, x in ipairs(mine) do
        if #t >= 4 then break end
        if type(x) == "number" and x == math.floor(x) and x > 0 and x < 1e9 then t[#t + 1] = { id = x }
        elseif type(x) == "string" and x ~= "" and #x <= Reserves.NAME_LEN then t[#t + 1] = { name = (x:gsub("|", "")) } end
      end
      if #t > 0 then out[name] = t end
    end
  end
  return out
end

local shareAt, sharing = -1e9, false
function Reserves:ShareList()
  local s, channel = self:Sheet(), self:GroupChannel()
  if not (s and s.live and s.show and channel) or sharing then return end
  local wait = shareAt + Reserves.SHARE_EVERY - GetTime()
  local function send()
    sharing = false
    local now, ch = Reserves:Sheet(), Reserves:GroupChannel()
    if not (now and now.live and now.show and ch) then return end
    shareAt = GetTime()
    HSQ.Comm:Send("SL", { l = Reserves.Pack(now.list) }, ch, nil, "ALERT", "SL")
  end
  if wait <= 0 then send() else sharing = true; C_Timer.After(wait, send) end
end

-- The sheet a raider looks at: somebody else's, or my own when I run it.
function Reserves:View()
  local s = self:Sheet()
  if s and s.live and s.open then
    return { mine = true, per = s.perPlayer, twice = s.twice, show = true, list = s.list, locked = not self:MayChange(HSQ.Members.me),
      my = s.list[HSQ.Members.me] or {} }
  end
  local r = self.remote
  if r and r.live and r.open then
    return { owner = r.owner, per = r.per, twice = r.twice, show = r.show, list = r.list or {}, locked = r.locked and #(self.myRemote or {}) > 0, my = self.myRemote or {} }
  end
end

-- Reserve or take back from my own window.
function Reserves:Mine(what, cancel)
  local v = self:View()
  if not v then return false end
  if v.mine then
    local ok, msg
    if cancel then ok, msg = self:Cancel(HSQ.Members.me, what, what) else ok, msg = self:Add(HSQ.Members.me, what, what) end
    return ok, msg
  end
  return self:RequestReserve(what, cancel)
end

HSQ.Comm:Register("SL", function(d, sender, channel)
  if type(d) ~= "table" or (channel ~= "RAID" and channel ~= "PARTY" and channel ~= "INSTANCE_CHAT") then return end
  local r = Reserves.remote
  if not (r and r.owner == sender and r.live and r.show) then return end
  r.list = Reserves.Unpack(d.l) or {}
  -- what I have on their sheet, also after a reload, and nothing once it is taken back
  Reserves.myRemote = r.list[HSQ.Members.me] or {}
  HSQ:Fire("RESERVES_CHANGED")
end, "Reserves")

-- After a reload of the loot master: the last minute goes on, and a sheet of
-- another day whose raid is long over is put away.
Reserves.KEEP = 36 * 3600
function Reserves:Wake()
  local s = self:Sheet()
  if not (s and s.live) then return end
  if not HSQ.RaidLoot:Active() and (self:Age() or 0) > Reserves.KEEP then self:Close(); return end
  if s.locked and not s.done then self:WatchLate() end
end

-- A raider who just came or reloaded asks what is up: they get the sheet, the
-- list, and by whisper what they have on it.
HSQ:On("LOOT_ASKED", function(sender)
  local s = Reserves:Sheet()
  if not (s and s.open) then return end
  Reserves:Broadcast()
  HSQ.Comm:Send("SA", { ok = true, list = Reserves:ListFor(sender) }, "WHISPER", sender, "ALERT")
end)

HSQ:On("RESERVES_CHANGED", function()
  local s = Reserves:Sheet()
  if s and s.live and s.show then Reserves:ShareList() end
end)
