-- Loot that somebody hands out from Hearthsquare's own loot pages (the session and the reserve
-- sheet of its Loot Office), for the raiders who have this addon. Raid loot runs on the small card
-- and this window by itself; these older two belong to pages that Hearthsquare shows and this
-- addon does not have, so their items and their sheet are shown here instead.
--   With Hearthsquare installed its own pop-up shows the items of a session: then only the sheet.
local _, HSQ = ...
local L, Session, Reserves, Raider, Settings = HSQ.L, HSQ.Session, HSQ.Reserves, HSQ.RaidLootRaider, HSQ.Settings
local function me() return HSQ.Members.me end

---------------------------------------------------------------------------
-- The reserve sheet of a loot master's Loot Office
---------------------------------------------------------------------------
-- Who else reserved what is not told on such a sheet: I see my own.
local view = Reserves.View
function Reserves:View()
  local v = view(self)
  if v then return v end
  local r = self.remote
  if r and r.open and r.owner and not r.live then
    return { owner = r.owner, per = r.per or 2, show = false, list = {}, locked = r.locked and true or false, my = self.myRemote or {}, sheet = true }
  end
end
-- (it never opened a window by itself in Hearthsquare, so it does not here)
local onReserves = Raider.OnReserves
function Raider:OnReserves()
  local v = Reserves:View()
  if v and v.sheet then return end
  return onReserves(self)
end

if not HSQ.lootOnly then return end

---------------------------------------------------------------------------
-- The items of a session: on the same card as raid loot, one after the other
---------------------------------------------------------------------------
local function over(item) return item.closed or type(item.due) == "number" and GetTime() >= item.due end

-- The oldest item I have not answered yet, else the last one I answered or won.
local function current()
  local s = Session.current
  if not s or s.live or s.owner == me() then return nil end
  local ask, done
  for i, item in pairs(s.items or {}) do
    if not item.live and not item.myHidden then
      local mine = item.awarded and item.awarded.to == me()
      if item.awarded then
        local at = Raider.wonAt and Raider.wonAt[item]
        if (mine or item.myResponse) and at and GetTime() - at < Raider.WON_SHOWN and (not done or i > done.i) then done = item end
      elseif Raider.Mine(item) then
        if item.myResponse then if not done or i > done.i then done = item end
        elseif not over(item) and (not ask or i < ask.i) then ask = item end
      end
    end
  end
  return ask or done
end
local live = Raider.Current
function Raider:Current() return live(self) or current() end

local watch = Raider.Watch
function Raider:Watch()
  watch(self)
  local s = Session.current
  if not s or s.live then return end
  for _, item in pairs(s.items or {}) do
    if item.awarded and not self.wonAt[item] then
      self.wonAt[item] = GetTime()
      -- (the winner hears of it, also after closing the card)
      if item.awarded.to == me() and self.ready and Settings:Get("lootPopup") then
        item.myHidden = nil
        if _G.InCombatLockdown and _G.InCombatLockdown() then self.held = true else self:ShowCard() end
      end
    end
  end
end

-- What the card says of such an item: its rule and its price, as the session's pop-up does.
local show = Raider.ShowCard
function Raider:ShowCard()
  local up, f = show(self), self.card
  if f and not f.session then
    f.session = true
    local refresh = f.Refresh
    function f:Refresh()
      refresh(self)
      local it = self.shownItem
      if not it or it.live or it.awarded or it.myResponse or it.style == "council" then return end
      local cost = tonumber(it.minBid) and string.format(L["Minimum bid: %d"], tonumber(it.minBid)) or tonumber(it.price) and string.format(L["Price: %d Warmarks"], tonumber(it.price)) or nil
      local rule = it.style == "sr" and L["Only those who reserved it can roll."] or it.ruleText or L["Up for loot"]
      self.sub:SetText(rule .. (cost and ", " .. cost or ""))
    end
    if up then f:Refresh() end
  end
  return up
end

-- A session's council reads the words of its pop-up, raid loot's council their keys.
local WORD = {}
for _, r in ipairs(Session.COUNCIL_RESPONSES) do WORD[r.key] = r.label end
local respond = Session.Respond
function Session:Respond(i, tier, extra)
  local item = self.current and self.current.items[i]
  if item and not item.live and extra and WORD[extra.resp] then
    extra = { resp = WORD[extra.resp], note = extra.note, bid = extra.bid }
  end
  return respond(self, i, tier, extra)
end

-- An item went up. (With Hearthsquare installed its UI/LootFrames.lua passes this on.)
HSQ:On("LOOT_ITEM_UP", function() Raider:OnItemUp() end)
