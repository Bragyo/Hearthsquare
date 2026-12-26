-- The page kit in the new look: how cards, tabs, buttons, lists, bars and boxes
-- are dressed. UI/Widgets.lua makes every part and asks here for its clothes when
-- the new look is on, so all pages get them at once and Classic never does.
--
-- Nothing here holds a page's words or rules. The signs (small gold pictures on
-- tabs, cards and buttons) are chosen by the English words, listed below.
local _, HSQ = ...
local Kit = HSQ:NewModule("HallKit")
local W, L, Util = HSQ.Widgets, HSQ.L, HSQ.Util

function Kit:On()
  local n = HSQ.NewLook
  return n ~= nil and n:On() and HSQ.Skin ~= nil and HSQ.Skin:Enabled() and true or false
end

---------------------------------------------------------------------------
-- Signs
---------------------------------------------------------------------------
Kit.CARDS = {
  ["Details"] = "eye", ["Add or change a line"] = "pencil", ["Professions"] = "hammer", ["Who's around"] = "tankard", ["Recipes"] = "scroll",
  ["Raiders"] = "people", ["Kills"] = "skull", ["Loot"] = "chest", ["Who joined and who left"] = "castlegate", ["Top contributors"] = "trophy",
  ["Coming up"] = "calendar", ["Classes"] = "shield", ["Your titles"] = "laurel", ["Your sign-up"] = "swords", ["Your role"] = "tank",
  ["Your reserves"] = "chest", ["Your record"] = "book", ["Your page"] = "pencil", ["Your orders"] = "scroll", ["Your loot lists"] = "checklist",
  ["Your game"] = "dice", ["Your choices"] = "eye", ["Your characters"] = "people", ["Your Wishlist"] = "star", ["Within reach"] = "mountain",
  ["Who knows it"] = "people", ["Who gave and who took"] = "handshake", ["Who crafts it"] = "anvil", ["Where to go"] = "compass",
  ["Where everyone is"] = "compass", ["What would be better"] = "star", ["What takes the space"] = "crate", ["What each rank may do"] = "key",
  ["What are you up to today?"] = "sun", ["Warmarks to award"] = "medal", ["Upgrades for me"] = "arrow", ["Upgrades a guildmate can craft"] = "anvil",
  ["Trial members"] = "hourglass", ["Towns"] = "townhall", ["Timeline"] = "hourglass", ["The rules, in order"] = "scales", ["The rules"] = "scales",
  ["Team details"] = "shield", ["Switched off"] = "moon", ["Supply plan"] = "crate", ["Supplied in the last 30 days"] = "flower",
  ["Still to get"] = "cart", ["Start a trial"] = "plus", ["Start a game"] = "dice", ["Standouts"] = "star", ["Standings"] = "trophy",
  ["Sign-ups"] = "handshake", ["Showcase"] = "gem", ["Short three raids in a row"] = "warning", ["Share your Wishlist"] = "megaphone",
  ["Roster"] = "book", ["Roles at level 60"] = "tank", ["Rewards"] = "gem", ["Reward"] = "gem", ["Reserve sheet"] = "checklist",
  ["Requests"] = "envelope", ["Request an item"] = "envelope", ["Reminders and sharing"] = "bell", ["Recent loot"] = "chest",
  ["Recent awards"] = "chest", ["Recent actions"] = "hourglass", ["Rate the picked enchant"] = "star", ["Raid teams"] = "shield",
  ["Providers"] = "crate", ["Profile"] = "helmet", ["Priority lists"] = "checklist", ["Post an order"] = "quill", ["Post a request"] = "quill",
  ["Post a group"] = "megaphone", ["Pick a statistic"] = "books", ["Performance report"] = "gear", ["People I've Met"] = "footprints",
  ["Opponents"] = "swords", ["On your Profile tab"] = "pin", ["Officers only"] = "padlock", ["Officer tools"] = "crown", ["New post"] = "quill",
  ["New event"] = "calendar", ["Near you"] = "compass", ["My recipes"] = "scroll", ["My raid nights"] = "calendar", ["My professions"] = "hammer",
  ["My list"] = "checklist", ["My enchants"] = "gem", ["Most prepared"] = "trophy", ["Message of the day"] = "megaphone", ["Matches"] = "handshake",
  ["Loot you've won"] = "trophy", ["Loot session"] = "hammer", ["Loot history"] = "book", ["Looking for group"] = "signpost", ["Levels"] = "chevron-two",
  ["Last seen"] = "lantern", ["Known enchants"] = "gem", ["Keep on me"] = "backpack", ["Items"] = "chest", ["Invites"] = "envelope",
  ["Invite helper"] = "handshake", ["In the raid"] = "swords", ["In the guild bank"] = "chest", ["How to start"] = "guidebook",
  ["How to earn"] = "coins", ["How streaks work"] = "guidebook", ["How it works"] = "guidebook", ["Honorable kills"] = "swords", ["History"] = "book",
  ["Head to head"] = "scales", ["Hard reserves"] = "padlock", ["Guild news"] = "scroll", ["Guild map"] = "map", ["Guild log"] = "book",
  ["Guild list"] = "checklist", ["Guild library"] = "books", ["Guild information"] = "scroll", ["Guild family"] = "familytree",
  ["Guestbook and kudos"] = "star", ["Guestbook"] = "book", ["Good to know"] = "candle", ["Gold over time"] = "coins", ["Friends"] = "handshake",
  ["For every boss"] = "skull", ["First steps"] = "footprints", ["Fight as a guild"] = "banner", ["Features"] = "gear",
  ["Everyone's plans today"] = "people", ["Events"] = "calendar", ["Earning rules"] = "scales", ["Credits"] = "laurel",
  ["Crafting orders"] = "anvil", ["Crafters"] = "anvil", ["Cooldowns"] = "hourglass", ["Consumable Managers"] = "potion",
  ["Comings and goings"] = "castlegate", ["Categories"] = "books", ["Bulk actions"] = "people", ["Bounty Board"] = "skull",
  ["Bought from the store"] = "coins", ["Boss progress"] = "skull", ["Boss by boss"] = "skull", ["Best runs for you"] = "mountain",
  ["Bank requests"] = "envelope", ["Automatic earning"] = "gear", ["Attendance"] = "calendar", ["All settings"] = "gear", ["All clear"] = "check",
  ["Album"] = "book", ["Add a reward"] = "plus", ["Add a player"] = "plus", ["About these numbers"] = "candle", ["Titles"] = "laurel",
  ["Boards"] = "trophy", ["Dungeons"] = "castlegate", ["Item level"] = "helmet", ["Reputation"] = "handshake", ["Warmarks"] = "medal",
  ["Alt claims"] = "people", ["Payouts"] = "coins", ["Inactive"] = "moon", ["Crowns deposits"] = "crowncoin", ["Loot awards"] = "chest",
}
Kit.TABS = {
  ["Who's around"] = "tankard", ["Guild chat"] = "chat", ["Officer chat"] = "crown", ["Communities"] = "people", ["Family chat"] = "familytree",
  ["Play"] = "dice", ["Records"] = "trophy", ["How to play"] = "guidebook", ["Friends"] = "handshake", ["Pages"] = "book",
  ["Guestbook"] = "quill", ["People I've Met"] = "footprints", ["Roster"] = "people", ["Census"] = "monthgrid", ["History"] = "book",
  ["News"] = "scroll", ["This week"] = "calendar", ["Guild info"] = "banner", ["Timeline"] = "hourglass", ["Guild log"] = "books",
  ["Ranks"] = "crown", ["Town"] = "townhall", ["Events"] = "calendar", ["Raid night"] = "swords", ["Raid teams"] = "shield",
  ["Attendance"] = "checklist", ["Readiness"] = "helmet", ["Be Prepared"] = "backpack", ["My loot"] = "chest", ["How it works"] = "guidebook",
  ["Loot master"] = "hammer", ["Loot Charter"] = "scales", ["Warmarks"] = "medal", ["Bounty Board"] = "skull", ["Contracts"] = "handshake",
  ["PvP"] = "swords", ["Overview"] = "coins", ["Contents"] = "chest", ["Requests"] = "envelope", ["Crowns"] = "crowncoin", ["Store"] = "cart",
  ["Flowers"] = "flower", ["Economy"] = "scales", ["Find a crafter"] = "search", ["Crafting orders"] = "scroll", ["Upgrades for me"] = "arrow",
  ["Cooldowns"] = "hourglass", ["Recipe book"] = "book", ["My professions"] = "hammer", ["Today"] = "sun", ["Group finder"] = "signpost",
  ["Wishlist"] = "star", ["Lists"] = "checklist", ["Legends"] = "laurel", ["Boards"] = "trophy", ["Dungeons"] = "castlegate", ["Gear"] = "helmet",
  ["Reputation"] = "handshake", ["Providers"] = "crate", ["My legend"] = "star", ["My statistics"] = "monthgrid", ["Guild map"] = "map",
  ["Roll call"] = "people", ["To do"] = "checklist", ["Trials"] = "hourglass", ["Actions"] = "hammer", ["My list"] = "checklist",
  ["Keep on me"] = "backpack", ["Bosses"] = "skull", ["Shopping"] = "cart", ["Enchants"] = "gem", ["Guild list"] = "banner",
  ["My record"] = "book", ["Most prepared"] = "trophy", ["Summary"] = "scroll", ["Supplies"] = "crate", ["Profile"] = "helmet",
  ["Talents"] = "star", ["Statistics"] = "monthgrid", ["Showcase and loot"] = "gem",
}
Kit.BUTTONS = {
  ["New event"] = "plus", ["New post"] = "plus", ["New team"] = "plus", ["Add reward"] = "plus", ["Add rule"] = "plus", ["Add plan"] = "plus",
  ["Add"] = "plus", ["Add friend"] = "handshake", ["Add star"] = "star", ["Add to list"] = "plus", ["Add to standby"] = "plus",
  ["+ Shopping list"] = "cart", ["Suggest lineup"] = "checklist", ["Away for a while..."] = "moon", ["Start raid"] = "swords", ["End raid"] = "swords",
  ["Whisper"] = "chat", ["Invite"] = "envelope", ["Invite to group"] = "envelope", ["Invite to guild"] = "envelope", ["Member card"] = "helmet",
  ["Ask who wants to group"] = "megaphone", ["Ask for it"] = "envelope", ["Ask to join"] = "envelope", ["Ask the guild"] = "megaphone",
  ["Send"] = "envelope", ["Pop out"] = "arrow", ["Edit"] = "pencil", ["Edit post"] = "pencil", ["Edit my page"] = "pencil",
  ["Design your page"] = "palette", ["Change banner"] = "banner", ["See my page"] = "eye", ["See their page"] = "eye", ["Open my page"] = "book",
  ["Social page"] = "book", ["My journey"] = "map", ["Look for friends"] = "search", ["Look for a group"] = "signpost",
  ["Post"] = "quill", ["Post an order"] = "quill", ["Post order"] = "quill", ["Post request"] = "quill", ["Save"] = "check", ["Save team"] = "check",
  ["Save event"] = "check", ["Save line"] = "check", ["Save list"] = "check", ["Save rights"] = "check", ["Save settings"] = "check",
  ["Save guild info"] = "check", ["Save note"] = "check", ["Save page"] = "check", ["Save count"] = "check", ["Save level"] = "check",
  ["Refresh"] = "refresh", ["Refresh from guild"] = "refresh", ["Request an item"] = "envelope", ["Request this item"] = "envelope",
  ["Award these Warmarks"] = "medal", ["Loot Atlas"] = "castlegate", ["Open the Loot Atlas"] = "castlegate", ["Choose from the Loot Atlas"] = "castlegate",
  ["Open in the Loot Atlas"] = "castlegate", ["Show in the Loot Atlas"] = "castlegate", ["How loot works in this guild"] = "guidebook",
  ["Reserve"] = "star", ["Hard reserve"] = "padlock", ["Lock"] = "padlock", ["Announce"] = "megaphone", ["Post rules to group"] = "megaphone",
  ["Practice"] = "dice", ["Start session"] = "hammer", ["Open session window"] = "arrow", ["Export"] = "scroll", ["Dispute this award"] = "scales",
  ["Customize"] = "pencil", ["Browse consumables"] = "potion", ["Consumable Managers"] = "people", ["Change my list"] = "checklist",
  ["Open as a window"] = "arrow", ["Rate enchants"] = "star", ["My enchants"] = "gem", ["Preview the reminder"] = "bell", ["Buy"] = "coins",
  ["Give"] = "crowncoin", ["Pay Crowns"] = "crowncoin", ["Pay crafter"] = "crowncoin", ["Pay deposit Crowns"] = "crowncoin",
  ["Say thanks"] = "flower", ["Send tonight's flowers"] = "flower", ["Change automatic earning"] = "gear", ["Take it"] = "handshake",
  ["I'll craft it"] = "hammer", ["Who knows it"] = "people", ["Mark as wanted"] = "star", ["Upgrades for me"] = "arrow",
  ["Privacy settings"] = "eye", ["Privacy"] = "eye", ["Change rights"] = "key", ["Shared tabs"] = "eye", ["Make this our town"] = "townhall",
  ["Base Builder"] = "hammer", ["Play the computer"] = "automaton", ["Open game"] = "dice", ["Start trial"] = "hourglass", ["Do it"] = "hammer",
  ["Preview"] = "eye", ["Support report"] = "scroll", ["Be Prepared"] = "backpack", ["Share with the guild"] = "megaphone",
  ["Set family code"] = "familytree", ["Post the summary to guild chat"] = "megaphone", ["Post summary to guild chat"] = "megaphone",
  ["Post to guild chat"] = "megaphone", ["Post to Trade chat"] = "megaphone", ["Post who is not ready"] = "megaphone", ["Import list"] = "scroll",
  ["Check attendance now"] = "checklist", ["Kudos"] = "star", ["Leave a note"] = "quill", ["Publish"] = "megaphone",
  ["Open Communities"] = "people", ["Battleground night"] = "swords", ["Use this list"] = "check", ["Save as my own list"] = "checklist",
  ["Loot and attendance"] = "chest", ["Collect now"] = "coins", ["Choose cards"] = "checklist", ["Tutorial"] = "guidebook",
}

-- The English lists above, by the words on screen (made once the language is set).
local said = {}
local function lookup(map, words)
  if type(words) ~= "string" or words == "" then return nil end
  local by = said[map]
  if not by then
    by = {}
    for en, sign in pairs(map) do by[L[en]:lower()] = sign end
    said[map] = by
  end
  return by[words:lower()] -- (a heading is shown with capitals)
end

-- Never red: what takes away, closes or says no (red is the main thing to do on a card).
local CALM = { ["Remove"] = true, ["Remove reward"] = true, ["Forget"] = true, ["Forget this player"] = true, ["Clear"] = true,
  ["Clear done"] = true, ["Clear my plans"] = true, ["Delete"] = true, ["Delete post"] = true, ["Delete team"] = true, ["Delete event"] = true,
  ["Take off"] = true, ["Decline"] = true, ["Reset to defaults"] = true, ["Remove from blacklist"] = true, ["Close"] = true, ["Back"] = true }

-- The picture file of a sign: the new look's own, else the one every look has.
function Kit.Sign(name)
  if not name then return nil end
  return HSQ.Skin:IconPath(name)
end

local function num(v, other) return type(v) == "number" and v or other end

---------------------------------------------------------------------------
-- Buttons and tabs: a small sign before the words, where there is room
---------------------------------------------------------------------------
local OFF_TINT = ":64:64:0:64:0:64:150:135:110"    -- the sign is pale on a button that is off

-- The words of a button in a row stay on one line, whatever its look: without this
-- the game breaks them in two when the lit button goes dark again.
function Kit:OneLine(b)
  local fs = b.rawFontString and b.rawFontString(b)
  if not fs or not fs.SetWordWrap then return end
  fs:SetWordWrap(false)
  fs:SetWidth(math.max(10, num(b:GetWidth(), 0) - 8))
end

-- Words wider than their plate get a little smaller (long words in other languages).
-- Done a moment later: pages first measure their buttons' words at full size to
-- set the width, and only what still does not fit after that shrinks.
local waiting
local function shrink(b)
  local fs = b.rawFontString and b.rawFontString(b)
  if not fs or not fs.SetTextScale then return end
  fs:SetTextScale(1)
  local need, room = num(fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth(), 0), num(b:GetWidth(), 0) - 14
  if need > room and room > 20 then fs:SetTextScale(math.max(0.72, room / need)) end
end
local function later(b)
  if not waiting then
    waiting = {}
    C_Timer.After(0, function()
      local all = waiting
      waiting = nil
      for one in pairs(all) do shrink(one) end
    end)
  end
  waiting[b] = true
end

local function write(b)
  local words = b.said or ""
  local path = b.sign and Kit.Sign(b.sign)
  if not path then b.rawText(b, words); later(b) return end
  local tint = (b.IsEnabled and not b:IsEnabled()) and OFF_TINT or ""
  b.rawText(b, "|T" .. path .. ":16:16:0:0" .. tint .. "|t " .. words)
  if b.signAlways then later(b) return end
  local fs = b.GetFontString and b:GetFontString()
  local need = fs and fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs and fs:GetStringWidth()
  if num(need, 0) + 14 > num(b:GetWidth(), 0) then b.rawText(b, words) end
  later(b)
end

-- Called once for every kit button (W.Button).
function Kit:Button(b)
  b.rawText, b.rawFontString = b.SetText, b.GetFontString
  function b:GetFontString() -- (whoever asks wants to measure: the words at full size)
    local fs = self.rawFontString and self.rawFontString(self)
    if fs and fs.SetTextScale then fs:SetTextScale(1); later(self) end
    return fs
  end
  function b:SetText(t)
    self.said = t ~= nil and tostring(t) or ""
    if not self.signFixed then self.sign = lookup(Kit.BUTTONS, self.said) end
    self.signRoom = self.sign ~= nil or nil -- (W.WidenToWords leaves room for it)
    if self.style == "crimson" and lookup(CALM, self.said) then self:SetStyle("stone") end
    write(self)
  end
  function b:GetText() return self.said end
  b:HookScript("OnSizeChanged", write)
  b:HookScript("OnEnable", write)
  b:HookScript("OnDisable", write)
end
function Kit:ButtonLook(b, look)
  if b.lookNow == look then return end
  b.lookNow = look
  if b.said and b.sign then write(b) end
end

-- Give a button a certain sign (name), or none (false).
function Kit:SetSign(b, name, always)
  if not b.rawText then return end
  b.sign, b.signFixed, b.signAlways = name or nil, true, always
  write(b)
end

local BANNER = 50 -- the room of a banner at each side of the tabs
Kit.TABS_H, Kit.TABS_GAP = 30, 12

-- One tab of a row (W.Tabs), sized to its words and sign. textW = its words' width.
function Kit:Tab(b, label, textW)
  b:SetHeight(28)
  b.sign, b.signFixed = Kit.TABS[label], true
  b.wide = math.max(80, math.floor(textW + (b.sign and 20 or 0) + 22))
  b.words = math.floor(textW + 12)
  b:SetWidth(b.wide)
  write(b)
end

-- A hall's row of tabs stands between the two banners.
-- The second row of tabs (Be Prepared has up to ten): with signs and side room when
-- they fit on one line, without when they don't.
function Kit:SubTab(b, label, textW)
  b.subSign, b.textW = Kit.TABS[label], textW
  Kit:SetSign(b, b.subSign or false)
end
function Kit:FitSubTabs(buttons, width)
  local room = width - 4 * (#buttons - 1)
  local words = 0
  for _, b in ipairs(buttons) do words = words + b.textW end
  local signs = words + 36 * #buttons <= room
  local side = signs and 18 or math.max(12, math.min(26, math.floor((room - words) / math.max(1, #buttons))))
  for _, b in ipairs(buttons) do
    b.tabWidth = math.floor(b.textW + side + (signs and 18 or 0))
    b:SetWidth(b.tabWidth)
    Kit:SetSign(b, signs and b.subSign or false)
    Kit:OneLine(b)
  end
end
function Kit:PlaceTabs(bar, body)
  bar:ClearAllPoints()
  bar:SetPoint("TOPLEFT", body, "TOPLEFT", BANNER, -1)
  bar:SetPoint("RIGHT", body, "RIGHT", -BANNER, 0)
  bar:SetHeight(Kit.TABS_H)
end
function Kit:PlaceTab(fr, body)
  fr:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(Kit.TABS_H + Kit.TABS_GAP))
  fr:SetPoint("BOTTOMRIGHT", body, "BOTTOMRIGHT", 0, 0)
end

---------------------------------------------------------------------------
-- Cards: nails in the corners, the sign on a red brush stroke, the name, a line
---------------------------------------------------------------------------
-- Is there something else in the row of the card's name (a button, a count)?
-- Then the name stands at the left, else in the middle.
local function busy(card)
  local top = card:GetTop()
  if type(top) ~= "number" then return true end
  local function inRow(o)
    if card.hallOwn[o] or o == card.body then return false end
    local t, b = o:GetTop(), o:GetBottom()
    if type(t) ~= "number" or type(b) ~= "number" then return false end
    return t > top - 26 and t <= top + 2 and t - b < 44
  end
  for _, o in ipairs({ card:GetRegions() }) do if inRow(o) then return true end end
  for _, o in ipairs({ card:GetChildren() }) do if inRow(o) then return true end end
  return false
end

local function placeHead(card, middle)
  if card.hallMiddle == middle then return end
  card.hallMiddle = middle
  card.title:ClearAllPoints()
  if middle then card.title:SetPoint("TOP", card, "TOP", 14, -9)
  else card.title:SetPoint("TOPLEFT", 54, -9) end
end
-- The cards of one page all stand the same way.
local THIN = 80
function Kit:PlaceHeads(page)
  local middle = true
  for _, c in ipairs(page.hallCards) do if c:IsVisible() and c.title:IsShown() and busy(c) then middle = false; break end end
  for _, c in ipairs(page.hallCards) do
    placeHead(c, middle)
    -- a card of one line has no room for the ornament: it would lie across the words
    c.hallThin = num(c:GetHeight(), THIN) < THIN
    c.divider:SetShown(c.badge:IsShown() and not c.hallThin)
  end
end

local function headSoon(card)
  local page = card.hallPage
  if page.headWaits then return end
  page.headWaits = true
  local function go() page.headWaits = nil; if page:IsVisible() then Kit:PlaceHeads(page) end end
  if _G.C_Timer and _G.C_Timer.After then _G.C_Timer.After(0, go) else go() end
end

function Kit:Card(card)
  local Skin = HSQ.Skin
  if not card.title then return end -- (a small card with no name: its words begin in the corners)
  Skin:Nails(card, true)
  -- the room of the sign. (No red brush stroke behind it any more: the painted signs
  -- of 2026-12-26 are in color, and the red ones were lost on it.)
  card.badge = card:CreateTexture(nil, "ARTWORK", nil, 0)
  card.badge:SetSize(30, 30)
  card.badge:SetPoint("RIGHT", card.title, "LEFT", -2, 0)
  card.sign = card:CreateTexture(nil, "ARTWORK", nil, 1)
  card.sign:SetSize(26, 26)
  card.sign:SetPoint("CENTER", card.badge, "CENTER", 0, 0)
  card.divider = card:CreateTexture(nil, "ARTWORK")
  card.divider:SetTexture(Skin:Path("divider"))
  card.divider:SetPoint("TOP", 0, -28)
  card.divider:SetSize(150, 10)
  card.headLine = card:CreateTexture(nil, "BORDER", nil, 2)
  card.headLine:SetHeight(1)
  card.headLine:SetPoint("TOPLEFT", 16, -33); card.headLine:SetPoint("TOPRIGHT", -16, -33)
  card.headLine:SetColorTexture(Skin:Role("rule", 0.38))
  Util.Crisp(card.headLine)
  card.title:ClearAllPoints()
  card.title:SetPoint("TOPLEFT", 54, -9)
  card.hallMiddle = false
  local set = card.title.SetText
  card.title.SetText = function(fs, t, ...)
    set(fs, t, ...)
    Kit:CardSign(card, t)
  end
  card.hallOwn = {}
  for _, o in ipairs({ card:GetRegions() }) do card.hallOwn[o] = true end
  Kit:CardSign(card, card.title:GetText())
  card.hallPage = card:GetParent()
  card.hallPage.hallCards = card.hallPage.hallCards or {}
  table.insert(card.hallPage.hallCards, card)
  card:HookScript("OnShow", headSoon)
  card:HookScript("OnSizeChanged", headSoon)
end

-- The sign beside a card's name, by the name; a card may say its own (card.signName).
function Kit:CardSign(card, words)
  local named = type(words) == "string" and words:find("%S") ~= nil
  card.badge:SetShown(named); card.sign:SetShown(named); card.divider:SetShown(named and not card.hallThin); card.headLine:SetShown(named)
  if not named then return end
  local found = card.signName or lookup(Kit.CARDS, words) or lookup(Kit.TABS, words) or card.signLast
  if not found then
    -- the hall it stands in
    local f = card
    for _ = 1, 12 do
      f = f and f.GetParent and f:GetParent()
      local id = f and rawget(f, "hallId")
      if id then found = HSQ.MainWindow.SECTION_ICONS[id]; break end
    end
  end
  card.signLast = found
  card.sign:SetTexture(Kit.Sign(found or "scroll"))
end

-- A picture with a brushed edge: p:Show2(path, width, height) shows the middle of it.
function Kit:Scene(host)
  local p = CreateFrame("Frame", nil, host)
  p.art = p:CreateTexture(nil, "ARTWORK")
  p.art:SetAllPoints()
  if p.CreateMaskTexture and p.art.AddMaskTexture then
    p.mask = p:CreateMaskTexture()
    p.mask:SetTexture(HSQ.Skin:Path("brush"), "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
    p.mask:SetAllPoints(p.art)
    p.art:AddMaskTexture(p.mask)
  end
  function p:Show2(path, w, h)
    self:SetSize(w, h)
    HSQ.Skin:FitPlate(self.art, path, w, h)
  end
  return p
end
-- The painting of a dungeon or raid (place = { map, name }), else the named scene.
function Kit.PlaceScene(place, scene)
  local Skin = HSQ.Skin
  return place and Skin:PlacePlate(place.map, place.name) or Skin:Path("scene-" .. scene)
end

-- A painted thing (a potion, a crown, a sleeping cat), or nil in Classic.
function W.Thing(name)
  return W.Hall() and HSQ.Skin:Path("thing-" .. name) or nil
end

-- The place in a ranking: a medal for the first three, a number for the rest.
local MEDALS = { "gold", "silver", "bronze" }
function W.Place(r, fs, place, text)
  local medal = W.Hall() and MEDALS[tonumber(place) or 0]
  if medal and not r.medal then
    r.medal = r:CreateTexture(nil, "ARTWORK")
    r.medal:SetSize(22, 22)
    r.medal:SetPoint("RIGHT", fs, "RIGHT", 4, 0)
  end
  if r.medal then
    r.medal:SetShown(medal ~= nil and medal ~= false)
    if medal then r.medal:SetTexture(HSQ.Skin:Path("medal-" .. medal)) end
  end
  fs:SetText(text or "")
  fs:SetAlpha(medal and 0 or 1)
end

-- A news post's painting, by the words in it: a dungeon or raid by name, else the
-- first of these lists with a word in the title, then in the text.
local NEWS = {
  { "recruiting", L["recruit,looking for,apply"] }, { "anniversary", L["anniversary,birthday"] },
  { "guildbank", L["guild bank,bank is,restock,deposit"] }, { "crafting", L["craft,profession,recipe"] },
  { "celebration", L["contest,party,celebrat,congratulations"] }, { "loot", L["loot,reserve"] },
  { "raid", L["raid,boss,is down"] }, { "dungeon", L["dungeon"] }, { "journey", L["leveling,quest"] },
  { "welcome", L["welcome,hello"] },
}
function Kit.NewsScene(title, body)
  local place = HSQ.Atlas and HSQ.Atlas:PictureOf(title)
  if place then return Kit.PlaceScene(place, place.raid and "news-raid" or "news-dungeon") end
  for _, text in ipairs({ title or "", body or "" }) do
    local low = Util.Lower(text)
    for _, n in ipairs(NEWS) do
      for word in n[2]:gmatch("[^,]+") do
        if low:find(Util.Lower(word), 1, true) then return HSQ.Skin:Path("scene-news-" .. n[1]) end
      end
    end
  end
  return HSQ.Skin:Path("scene-townhall")
end

-- The shield of a rank by its place, the Guild Master's crown first.
local RANKS = { "crown", "star", "swords", "tower", "hammer", "book", "lantern", "leaf", "acorn" }
function Kit.RankShield(rank)
  return HSQ.Skin:Path("rank-" .. (RANKS[(rank or 0) + 1] or "plain"))
end

-- The brass ring round a portrait, on a texture that is already in place.
function Kit.Ring(t, size)
  t:SetTexture(HSQ.Skin:Path("ring"))
  t:SetTexCoord(0, 1, 0, 1)
  t:SetSize(size, size)
end

-- The tick beside a chosen line.
function W.TickArt()
  return W.Hall() and HSQ.Skin:Path("tick") or "Interface\\Buttons\\UI-CheckBox-Check"
end

-- The wax seal, stamped on a card.
function Kit:Seal(host, size)
  local t = host:CreateTexture(nil, "OVERLAY")
  t:SetTexture(HSQ.Skin:Path("seal"))
  t:SetSize(size or 46, size or 46)
  return t
end

-- A part of a card that is a card of its own in Classic: the same handles, no frame.
function Kit:Part(host)
  local f = CreateFrame("Frame", nil, host)
  f.body = f
  f.title = W.Text(f, "", "GameFontNormalSmall")
  f.title:Hide()
  function f:SetTitle() end
  return f
end

-- Things that may stand in the row of a card's name without pushing it aside.
function Kit:InHead(card, ...)
  for _, o in ipairs({ ... }) do card.hallOwn[o] = true end
end

-- A stat tile: its picture large on the paper.
function Kit:Tile(t)
  t.icon:SetSize(34, 34)
  t.icon:ClearAllPoints()
  t.icon:SetPoint("LEFT", 11, 0)
  -- (the number in the plain hand: the heading's letters draw small, low figures)
  if _G.HSQNumberFont then t.value:SetFontObject(_G.HSQNumberFont) end
  t.value:SetPoint("TOPLEFT", t.icon, "TOPRIGHT", 9, 1)
  t.label:SetPoint("BOTTOMLEFT", t.icon, "BOTTOMRIGHT", 9, 0)
end

---------------------------------------------------------------------------
-- Rows of a list
---------------------------------------------------------------------------
-- A player's row stands on a plank stained in a dark shade of the class color (the
-- user's pick, 2026-12-25): dark from start to end, no bright end.
-- fixed color: the stains, one per class, fuller than the game's class colors. The
-- shaman's blue is deeper and the mage's goes to ice: dark, the game's own two look alike
local STAIN = {
  WARRIOR = { 0.69, 0.49, 0.28 }, PALADIN = { 0.85, 0.38, 0.58 }, HUNTER = { 0.50, 0.70, 0.23 },
  ROGUE = { 0.91, 0.81, 0.12 }, PRIEST = { 0.60, 0.62, 0.66 }, SHAMAN = { 0.13, 0.35, 1 },
  MAGE = { 0.12, 0.74, 0.86 }, WARLOCK = { 0.56, 0.40, 0.88 }, DRUID = { 0.94, 0.42, 0 },
  HOUSE = { 0.72, 0.13, 0.09 }, -- (news about nobody: the crimson of our own buttons)
}
-- fixed color: the names on them, light in their own hue
local INK = {
  WARRIOR = { 0.89, 0.74, 0.56 }, PALADIN = { 1, 0.67, 0.81 }, HUNTER = { 0.70, 0.87, 0.48 },
  ROGUE = { 1, 0.96, 0.41 }, PRIEST = { 1, 1, 1 }, SHAMAN = { 0.47, 0.67, 1 },
  MAGE = { 0.38, 0.88, 0.97 }, WARLOCK = { 0.76, 0.67, 1 }, DRUID = { 1, 0.60, 0.24 },
  HOUSE = { 1, 0.82, 0.35 },
}
local START, FINISH = 0.70, 0.43 -- how much of the stain is left at the row's two ends
local LIGHTEST = 0.125           -- no stain is lighter than this, so light words read on every class

local stains = {}
-- The two ends of a class's stain and the ink of its name on it.
function Kit.Stain(class)
  local s = stains[class]
  if s then return s end
  local Palette = HSQ.Palette
  local c = STAIN[class] or _G.RAID_CLASS_COLORS and _G.RAID_CLASS_COLORS[class]
  if type(c) ~= "table" then return nil end
  local r, g, b = c[1] or c.r, c[2] or c.g, c[3] or c.b
  local k = START
  while k > 0.1 and Palette.Luminance({ r * k, g * k, b * k }) > LIGHTEST do k = k - 0.02 end
  local e = k * FINISH / START
  s = { from = { r * k, g * k, b * k }, to = { r * e, g * e, b * e }, glow = { r, g, b } }
  -- (the dark wood under the stain takes a little of its light)
  s.ground = { s.from[1] * 0.85, s.from[2] * 0.85, s.from[3] * 0.85 }
  s.ink = Palette.EnsureContrast(INK[class] or { HSQ.HubWall.PlateInk(class) }, s.ground, 4.5)
  stains[class] = s
  return s
end

-- The class behind each color code ("ff7c0a" -> its token).
local classCode
local function classOfHex(hex)
  if not classCode then
    classCode = {}
    for class, c in pairs(_G.RAID_CLASS_COLORS or {}) do
      if type(c) == "table" and type(c.r) == "number" then
        for _, up in ipairs({ 0, 0.5 }) do -- (both ways of rounding are in use)
          classCode[string.format("%02x%02x%02x", math.floor(c.r * 255 + up), math.floor(c.g * 255 + up), math.floor(c.b * 255 + up))] = class
        end
      end
    end
  end
  return classCode[hex:lower()]
end
-- The class of a color given as { r, g, b }, or nil when it is no class color.
local function classOfColor(c)
  if type(c) ~= "table" or type(c[1]) ~= "number" then return nil end
  return classOfHex(string.format("%02x%02x%02x", math.floor(c[1] * 255), math.floor(c[2] * 255), math.floor(c[3] * 255)))
    or classOfHex(string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5)))
end

-- Color codes in a text on the plank: a class color takes that name's ink, any other
-- is made light enough to read.
local woodCodes = {}
function Kit:WoodText(text, class)
  if type(text) ~= "string" or not text:find("|c", 1, true) then return text end
  local s = Kit.Stain(class)
  if not s then return text end
  local mine = woodCodes[class] or {}
  woodCodes[class] = mine
  return (text:gsub("|c(%x%x)(%x%x%x%x%x%x)", function(a, hex)
    local to = mine[hex]
    if not to then
      local c = classOfHex(hex) == class and s.ink
        or HSQ.Palette.EnsureContrast({ tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255 }, s.ground, 4.5)
      to = string.format("%02x%02x%02x", math.floor(c[1] * 255 + 0.5), math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
      mine[hex] = to
    end
    return "|c" .. a .. to
  end))
end

-- A thin line under a row, in place of Classic's stripes.
function Kit:RowLine(r)
  local t = r:CreateTexture(nil, "BACKGROUND")
  t:SetHeight(1)
  t:SetPoint("BOTTOMLEFT", 2, 0); t:SetPoint("BOTTOMRIGHT", -2, 0)
  t:SetColorTexture(HSQ.Skin:Role("rule", 0.30))
  Util.Crisp(t)
  return t
end

-- One text of a row: light on the plank (class given), its own ink on paper again.
local function light(fs, class, c)
  if class then
    fs.hallWood = class
    fs:SetTextColor(c[1], c[2], c[3])
    fs:SetShadowColor(HSQ.Skin:Role("shade", 0.95)); fs:SetShadowOffset(1, -1)
  elseif fs.hallWood then
    fs.hallWood = nil
    local def = HSQ.Skin.INK_MAP[fs.hallFont or ""]
    local ink = HSQ.Skin.INK[def and def[4] or "text"] or HSQ.Skin.INK.text
    fs:SetTextColor(ink[1], ink[2], ink[3])
    fs:SetShadowOffset(0, 0)
  end
end

-- The plank's parts, made once per row. `icon`: the class picture it starts behind
-- (nil: it starts at the row's left edge).
local BOARD, WOOD = 64, 512 -- the wood picture: boards of 64 px in 512
local planks = 0
local function makePlank(r, icon)
  local Skin = HSQ.Skin
  local h = num(r:GetHeight(), 40)
  local p = { all = {} }
  planks = planks + 1
  local function part(layer, sub)
    local t = r:CreateTexture(nil, layer, nil, sub)
    p.all[#p.all + 1] = t
    return t
  end
  local function lay(t)
    if icon then t:SetPoint("TOPLEFT", icon, "CENTER", -math.floor(num(icon:GetWidth(), 20) * 0.34), h / 2 - 1)
    else t:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -1) end
    t:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 2)
  end
  p.wood = part("BORDER", 2); lay(p.wood)
  p.wood:SetTexture(Skin:Path("leather"))
  local top = (planks % 8) * BOARD + 7
  p.wood:SetTexCoord(0, 1, top / WOOD, (top + math.min(h, BOARD - 14)) / WOOD)
  p.stain = part("BORDER", 3); lay(p.stain)
  p.stain:SetColorTexture(1, 1, 1, 1) -- fixed color: white, the gradient gives the color
  p.shade = part("BORDER", 4); lay(p.shade)
  p.shade:SetColorTexture(1, 1, 1, 1) -- fixed color: white, the gradient gives the color
  if p.shade.SetGradient and _G.CreateColor then
    pcall(p.shade.SetGradient, p.shade, "VERTICAL", _G.CreateColor(0, 0, 0, 0.26), _G.CreateColor(0, 0, 0, 0)) -- fixed color: a soft shadow at the foot
  end
  p.warm = part("BORDER", 5); lay(p.warm)
  p.warm:SetColorTexture(Skin:Role("mark", 0.15))
  p.top = part("BORDER", 6)
  p.top:SetPoint("TOPLEFT", p.wood, "TOPLEFT", 0, 0); p.top:SetPoint("TOPRIGHT", p.wood, "TOPRIGHT", 0, 0)
  p.foot = part("BORDER", 6)
  p.foot:SetPoint("BOTTOMLEFT", p.wood, "BOTTOMLEFT", 0, 0); p.foot:SetPoint("BOTTOMRIGHT", p.wood, "BOTTOMRIGHT", 0, 0)
  p.last = part("BORDER", 6)
  p.last:SetPoint("TOPRIGHT", p.wood, "TOPRIGHT", 0, 0); p.last:SetPoint("BOTTOMRIGHT", p.wood, "BOTTOMRIGHT", 0, 0)
  p.top:SetHeight(1); p.foot:SetHeight(1); p.last:SetWidth(1)
  Util.Crisp(p.top); Util.Crisp(p.foot); Util.Crisp(p.last)
  if icon then
    p.glow = part("BORDER", 7)
    p.glow:SetTexture(Skin:Path("ring")) -- (a second ring behind the gold one, in the class color)
    local out = num(icon:GetWidth(), 20) >= 24 and 5 or 4
    p.glow:SetPoint("TOPLEFT", icon, "TOPLEFT", -out, out); p.glow:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", out, -out)
  end
  return p
end

-- A row that is a player: the plank in the class color, the name in its light ink and
-- the other words in cream. Call it before the row's words are set. Returns true while
-- the plank shows; the caller then leaves the inks alone. class = nil: back to paper.
--   o = { name = text, icon = picture, words = { texts }, selected, faint = true for somebody offline }
local CREAM = { text = { 0.97, 0.89, 0.73 }, faint = { 0.84, 0.76, 0.62 } } -- fixed color: words on dark wood
function Kit:Person(r, class, o)
  local s = class and Kit.Stain(class)
  if not s then
    if r.plank then
      for _, t in ipairs(r.plank.all) do t:Hide() end
      if o.name then light(o.name) end
      for _, fs in ipairs(o.words or {}) do light(fs) end
    end
    return false
  end
  local p = r.plank
  if not p then p = makePlank(r, o.icon); r.plank = p end
  for _, t in ipairs(p.all) do t:Show() end
  if p.class ~= class then
    p.class = class
    local a, b = s.from, s.to
    if p.stain.SetGradient and _G.CreateColor then
      pcall(p.stain.SetGradient, p.stain, "HORIZONTAL", _G.CreateColor(a[1], a[2], a[3], 0.80), _G.CreateColor(b[1], b[2], b[3], 0.76))
    else
      p.stain:SetColorTexture(a[1], a[2], a[3], 0.80)
    end
    if p.glow then p.glow:SetVertexColor(s.glow[1], s.glow[2], s.glow[3], 0.9) end
  end
  local on = o.selected and true or false
  p.warm:SetShown(on); p.last:SetShown(on)
  for _, t in ipairs({ p.top, p.foot, p.last }) do
    if on then t:SetColorTexture(HSQ.Skin:Role("chromeGold", 1)) else t:SetColorTexture(HSQ.Skin:Role("trimLine", 0.85)) end
  end
  for _, fs in ipairs(o.words or {}) do light(fs, class, o.faint and CREAM.faint or CREAM.text) end
  if o.name then light(o.name, class, s.ink) end
  return true
end
-- The same for rows made outside the kit; does nothing in Classic.
function W.Person(r, class, o)
  return Kit:On() and Kit:Person(r, class, o)
end

-- A row of a table (W.List and the Roster): a name written in a class color makes it a
-- player's row. text = the cell's text with its color code.
function Kit:ListRow(r, text, fs, words, d, icon)
  local hex = type(text) == "string" and text:match("|c%x%x(%x%x%x%x%x%x)")
  local class = hex and classOfHex(hex)
  if class and hex:lower() == "ffffff" and not d.member then class = nil end -- (a priest's white is everybody's white)
  if d.wood ~= nil then class = d.wood or nil end
  Kit:Chosen(r, class and d.selected)
  return Kit:Person(r, class, { name = fs, icon = icon, words = words, selected = d.selected, faint = d.offline })
end

-- The frame round a picture: a gold ring for a class, a metal one (in the item's
-- quality color) for a thing from the game, none for our own signs.
function Kit:Picture(icon, host)
  if icon.hallSet then return end
  icon.hallSet = icon.SetTexture
  icon.SetTexture = function(self, v, ...)
    self.hallLast, self.hallClass = v, nil
    return self.hallSet(self, v, ...)
  end
  icon.ring = host:CreateTexture(nil, "ARTWORK", nil, 3)
  icon.ring:SetTexture(HSQ.Skin:Path("ring"))
  icon.ring:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2); icon.ring:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
  icon.metal = host:CreateTexture(nil, "ARTWORK", nil, 3)
  icon.metal:SetTexture(HSQ.Skin:Path("itemframe"))
  icon.metal:SetPoint("TOPLEFT", icon, "TOPLEFT", -2, 2); icon.metal:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", 2, -2)
  icon.ring:Hide(); icon.metal:Hide()
end
function Kit:Framed(icon, quality)
  if not icon.ring then return end
  local v = icon.hallLast
  local ours = type(v) == "string" and v:find("Hearthsquare", 1, true) ~= nil
  local class = icon.hallClass ~= nil
  icon.ring:SetShown(class)
  local metal = v ~= nil and not class and not ours
  icon.metal:SetShown(metal)
  if metal then
    if quality then icon.metal:SetVertexColor(quality[1], quality[2], quality[3])
    else icon.metal:SetVertexColor(HSQ.Skin:Role("trimLine", 1)) end
  end
end

-- A class picture in a row of its own making: the ring round it.
function W.RingIcon(icon)
  if not W.Hall() or not icon.GetParent then return end
  Kit:Picture(icon, icon:GetParent())
  Kit:Framed(icon)
end

-- The picked row: a red edge at its left, beside the golden tint.
function Kit:Chosen(r, on)
  if on and not r.selEdge then
    r.selEdge = r:CreateTexture(nil, "BORDER", nil, 1)
    r.selEdge:SetWidth(3)
    r.selEdge:SetPoint("TOPLEFT", 0, 0); r.selEdge:SetPoint("BOTTOMLEFT", 0, 0)
    r.selEdge:SetColorTexture(HSQ.Skin:Role("bad"))
  end
  if r.selEdge then r.selEdge:SetShown(on and true or false) end
end

-- One row of W.RichList, when it is made: the name a little higher, so the row's
-- brass edges keep clear of both lines.
function Kit:RichMade(r)
  Kit:Picture(r.icon, r)
  local low = num(r:GetHeight(), 40) < 40 -- (the small rows need every pixel)
  r.lineDrop = low and -2 or 1
  r.titleTop = low and 2 or 1
  r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 11, r.titleTop)
  r.lineIn = 11
  r.line:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 11, r.lineDrop)
end
-- Where the name stands: in the middle of the row when nothing is under it; a little
-- lower than Classic's above one line (it touched the row's edge); at the top when the
-- text below may take two lines.
local function placeTitle(r, d)
  local alone = type(d.line) ~= "string" or not d.line:find("%S")
  local how = alone and "middle" or r.line.wraps and "top" or "over"
  if r.titleHow == how then return end
  r.titleHow = how
  r.title:ClearAllPoints()
  if alone then r.title:SetPoint("LEFT", r.icon, "RIGHT", 11, 0)
  else r.title:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 11, how == "top" and r.titleTop or r.titleTop - 3) end
  r.title:SetPoint("RIGHT", r, "RIGHT", -((r.rightW or 100) + 10), 0)
end

-- One row of W.RichList, once its picture is set and before its words are. Returns true
-- for a player's row: one with a class picture, or a member's name in a class color.
-- The row's data may say so itself: wood = the class, or false for never.
function Kit:RichRow(r, d)
  placeTitle(r, d)
  Kit:Chosen(r, d.selected)
  Kit:Framed(r.icon, d.link and d.color or nil)
  local class = r.icon.hallClass
  if d.wood ~= nil then class = d.wood or nil
  elseif not class and (d.member or d.menuName) and not d.link then
    class = classOfColor(d.color)
    if not class then -- the color may be written in the name itself
      local hex = type(d.title) == "string" and d.title:match("|c%x%x(%x%x%x%x%x%x)")
      class = hex and classOfHex(hex)
    end
    if class == "PRIEST" then -- (white is everybody's white: ask who it is)
      local m = d.member and HSQ.Members and HSQ.Members:Get(d.member)
      if m and m.class ~= "PRIEST" then class = nil end
    end
  end
  r.woodWords = r.woodWords or { r.line, r.right }
  return Kit:Person(r, class, { name = r.title, icon = r.icon, words = r.woodWords, selected = d.selected })
end

---------------------------------------------------------------------------
-- Bars, boxes and ticks
---------------------------------------------------------------------------
function Kit:Meter(m)
  m.fill:SetTexture(HSQ.Skin:Path("bar-fill"))
  m.fill:SetTexCoord(0.03, 0.97, 0, 1)
  m.fill.SetColorTexture = function(self, r, g, b, a) self:SetVertexColor(r, g, b, a or 1) end
  m.fill:SetColorTexture(HSQ.Skin:Role("fill"))
  m.rim = HSQ.Skin:Plate(m, "bar-frame", "ARTWORK", 1)
  m.text:SetFontObject(HSQ.Skin:Font(_G.UIParent, "GameFontHighlightSmall")) -- light: the bar is dark
  if m.text.SetShadowColor then m.text:SetShadowColor(HSQ.Skin:Role("shade", 0.9)); m.text:SetShadowOffset(1, -1) end
end

-- A column of a chart: gold that is lighter at its top, in a thin dark edge.
function Kit:Column(b)
  local r, g, bl = HSQ.Skin:Role("fill")
  if b.tex.SetGradient and _G.CreateColor then
    b.tex:SetColorTexture(1, 1, 1, 1) -- fixed color: white, the gradient gives the color
    pcall(b.tex.SetGradient, b.tex, "VERTICAL", _G.CreateColor(r * 0.62, g * 0.42, bl, 1), _G.CreateColor(math.min(1, r * 1.22), math.min(1, g * 1.45), bl * 2.6, 1))
  end
  local edge = b:CreateTexture(nil, "BORDER")
  edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, 0)
  edge:SetColorTexture(HSQ.Skin:Role("edge"))
end

function Kit:ScrollBar(s)
  s.track:Hide()
  s.trackArt = HSQ.Skin:NineSlice(s, "scroll-track", 4, "BACKGROUND", 0)
  s:SetThumbTexture(HSQ.Skin:Path("scroll-thumb"))
  s.thumb = s.GetThumbTexture and s:GetThumbTexture()
  if s.thumb then s.thumb:SetSize(10, 30); s.thumb:SetVertexColor(1, 1, 1) end
end

-- A tick box: the painted box, the gold tick in it. inset = the empty rim round it.
function Kit:Check(cb, inset)
  inset = inset or 3
  local function fit(t) if t then t:ClearAllPoints(); t:SetPoint("TOPLEFT", inset, -inset); t:SetPoint("BOTTOMRIGHT", -inset, inset) end end
  local box, tick = HSQ.Skin:Path("box"), HSQ.Skin:Path("tick")
  cb:SetNormalTexture(box); fit(cb.GetNormalTexture and cb:GetNormalTexture())
  cb:SetPushedTexture(box); fit(cb.GetPushedTexture and cb:GetPushedTexture())
  cb:SetCheckedTexture(tick); fit(cb.GetCheckedTexture and cb:GetCheckedTexture())
  cb:SetHighlightTexture(box)
  local hl = cb.GetHighlightTexture and cb:GetHighlightTexture()
  fit(hl)
  if hl and hl.SetBlendMode then hl:SetBlendMode("ADD"); hl:SetAlpha(0.25) end
end

function Kit:Slider(s)
  if s.SetBackdrop then s:SetBackdrop(nil) end
  s.trackArt = s:CreateTexture(nil, "BACKGROUND")
  s.trackArt:SetTexture(HSQ.Skin:Path("slider-track"))
  s.trackArt:SetPoint("LEFT", 0, 0); s.trackArt:SetPoint("RIGHT", 0, 0)
  s.trackArt:SetHeight(9)
  s:SetThumbTexture(HSQ.Skin:Path("slider-knob"))
  local knob = s.GetThumbTexture and s:GetThumbTexture()
  if knob then knob:SetSize(18, 18) end
end

---------------------------------------------------------------------------
-- An empty list: one of the painted still lifes
---------------------------------------------------------------------------
local EMPTY = { book = "closed-ledger", journal = "closed-ledger", ledger = "closed-ledger", loot = "empty-shelf", camp = "quiet-road",
  spyglass = "quiet-road", gate = "quiet-road", news = "empty-mailbox", noticeboard = "empty-mailbox", lantern = "sleeping-cat",
  tavern = "empty-chair", gametable = "empty-chair" }
local PLAIN = { "sleeping-cat", "empty-chair", "empty-mailbox", "empty-shelf", "quiet-road", "closed-ledger" }

-- The painting for an empty list: the one its sketch asks for, else one by its words
-- (always the same for the same words). nil when there is no room for it.
function Kit:EmptyArt(sketch, words, w, h)
  if type(w) ~= "number" or type(h) ~= "number" or w < 170 or h < 150 then return nil end
  local name = EMPTY[sketch or ""]
  if not name then
    local n = 0
    for i = 1, #(words or "") do n = (n + words:byte(i)) % 9973 end
    name = PLAIN[n % #PLAIN + 1]
  end
  return HSQ.Skin:Path("thing-" .. name)
end

---------------------------------------------------------------------------
-- The month and the role bars of the War Room
---------------------------------------------------------------------------
-- A day of a month: a small tile, red when picked, gold when something is on.
function Kit:Day(cell)
  cell.tile = cell:CreateTexture(nil, "BACKGROUND", nil, -1)
  cell.tile:SetAllPoints()
  cell.num:ClearAllPoints()
  cell.num:SetPoint("CENTER", 0, 0)
  cell.dot:SetPoint("BOTTOM", cell, "BOTTOM", 0, 2)
  function cell:Paint(busyDay, picked)
    local Skin = HSQ.Skin
    self.tile:SetTexture(Skin:Path(picked and "day-red" or "day-plain"))
    if busyDay and not picked then self.tile:SetVertexColor(Skin:Role("gold")) else self.tile:SetVertexColor(1, 1, 1) end
    local ink = picked and Skin:PlateInk("crimson") or Skin.INK.text
    self.num:SetTextColor(ink[1], ink[2], ink[3])
    self.num:SetAlpha(1)
    if picked then self.dot:SetColorTexture(ink[1], ink[2], ink[3]) else self.dot:SetColorTexture(Skin:Role("bad")) end
  end
end

-- A role bar: the sign and the role's name at the left, the count at the right.
local ROLE_SIGN = { tank = "tank", heal = "healer", dps = "damage" }
function Kit:RoleMeter(m, host, role)
  m.text:Hide()
  m.word = W.Text(host, L[HSQ.Events.ROLE_LABEL[role]], "GameFontHighlightSmall")
  m.word:SetWordWrap(false)
  m.count = W.Text(host, "", "GameFontHighlightSmall", "RIGHT")
  m.roleIcon:SetParent(host)
  m.roleIcon:SetTexture(Kit.Sign(ROLE_SIGN[role]))
  m.roleIcon:SetSize(16, 16)
  function m:Place(y, width)
    local left = math.min(110, math.floor(width * 0.30))
    self.roleIcon:ClearAllPoints(); self.roleIcon:SetPoint("TOPLEFT", host, "TOPLEFT", 2, -y)
    self.word:ClearAllPoints(); self.word:SetPoint("LEFT", self.roleIcon, "RIGHT", 5, 0); self.word:SetWidth(left - 24)
    self.count:ClearAllPoints(); self.count:SetPoint("TOPRIGHT", host, "TOPRIGHT", -2, -(y + 2)); self.count:SetWidth(48)
    self:ClearAllPoints()
    self:SetSize(math.max(30, width - left - 54), 11)
    self:SetPoint("TOPLEFT", host, "TOPLEFT", left, -(y + 3))
  end
end
