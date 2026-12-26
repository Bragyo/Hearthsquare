-- The friends section: the people you play with (the game's friends lists and
-- everyone among them who runs Hearthsquare), your own page, the album of pages
-- this computer holds, the guestbook of your page, and the private book of the
-- people you have played with. Works with or without a guild.
-- Also adds the Communities tab to the Tavern.
-- Every tab is built from the shared page parts: stat tiles on top, cards with
-- rich rows below, and a layout() that runs again whenever the window is resized.
-- The section's name is written in ONE place: the RegisterSection call below.
local _, HSQ = ...
local MainWindow, W, L, Util, Theme = HSQ.MainWindow, HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Theme
local Pages, Friends = HSQ.Pages, HSQ.Friends

local Camp = {}
HSQ.FriendsCamp = Camp -- (the page's own small helpers, kept here so the specs can reach them)

local GAP, TILE_H = 10, 52
local BAR = 24 -- room a scroll bar takes at the right of a scrolling area
local DAY = 86400
local DOT = "  \194\183  "
local ICONS = "Interface\\Icons\\"

---------------------------------------------------------------------------
-- Small helpers shared by the tabs
---------------------------------------------------------------------------
local function icon(name, fallback)
  local p = HSQ.Skin and HSQ.Skin:IconPath(name)
  return p or (ICONS .. fallback)
end

-- Width and height of a tab, or nil while it has no size yet.
local function size(f)
  local w, h = f:GetWidth(), f:GetHeight()
  if type(w) ~= "number" or type(h) ~= "number" or w < 10 then return nil end
  return w, h
end

local function place(frame, parent, x, y, w, h)
  frame:ClearAllPoints()
  frame:SetPoint("TOPLEFT", parent, "TOPLEFT", x, -y)
  frame:SetSize(math.max(10, w), math.max(10, h))
end

-- A list inside a card: leaves room below for the "N more (scroll)" note and for
-- a row of buttons (bottom = how much to leave).
local function fill(list, parent, bottom)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, bottom or 12)
end

-- Long "nothing here" notes wrap inside their list instead of running past the card.
local function fitEmpty(list, width)
  if not list.empty then return end
  if type(width) ~= "number" then width = list:GetWidth() end
  if type(width) ~= "number" then return end
  list.empty:SetWidth(math.max(40, width - 16))
  list.empty:SetWordWrap(true)
end

-- The picked row of a list shows clearly: a stronger gold wash than the kit's.
local function strongSelect(list)
  for _, r in ipairs(list.rows or {}) do
    if r.sel and r.sel.SetColorTexture then r.sel:SetColorTexture(HSQ.Skin:Role("wash", 0.42)) end
  end
end

local function wrapped(parent, font)
  local fs = W.Text(parent, "", font or "GameFontHighlightSmall")
  fs:SetWordWrap(true)
  fs:SetJustifyH("LEFT")
  fs:SetJustifyV("TOP")
  fs:SetSpacing(3)
  return fs
end

-- A scrolling area whose scroll bar only shows while there is something to scroll.
local function quietScroll(parent)
  local scroll = W.Scroll(parent)
  scroll.scrollBarHideable = true -- the game's scroll frame shows the bar again when it's needed
  local bar = scroll.ScrollBar
  if type(bar) == "table" and bar.Hide then bar:Hide() end
  return scroll
end

-- How wide a button wants to be for its words.
local function natural(button)
  local fs = button.GetFontString and button:GetFontString()
  local w = fs and fs.GetStringWidth and fs:GetStringWidth()
  if type(w) ~= "number" or w <= 0 then w = 100 end
  return math.floor(w + 28)
end

local function classOf(name)
  if not name then return nil end
  local m = HSQ.Members:Get(name)
  if m and m.class then return m.class end
  local gear = name ~= HSQ.Members.me and HSQ.Gear:Get(name)
  return gear and gear.class or nil
end

local function classColor(class)
  local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
  if c then return { c.r, c.g, c.b } end
end

-- A name in its class's color (plain when the class isn't known).
local function coloredName(name, class)
  if not class then return name end
  return HSQ.MemberCard.ClassColor(class) .. name .. "|r"
end

-- "Level 60 Mage", with whatever is known.
local function whoLine(level, class)
  local parts = {}
  if level then parts[#parts + 1] = L["Level"] .. " " .. level end
  local label = class and HSQ.Census.CLASS_LABEL[class]
  if label then parts[#parts + 1] = L[label] end
  return table.concat(parts, " ")
end

local function offlineLine(seen)
  if not seen then return L["Offline"] end
  local days = math.floor((Util.Now() - seen) / DAY)
  if days <= 0 then return L["Offline, seen today"] end
  return HSQ.Util.Plural(days, L["Offline, seen yesterday"], L["Offline, seen %d days ago"])
end

-- A rich row about a person: class icon and class-colored name when the class
-- is known, another picture otherwise.
local function person(row, name, class, fallback)
  if type(name) == "string" and name ~= "" then row.menuName = name end -- right-click: the name menu
  class = class or classOf(name)
  if class then
    row.setIcon = function(tex) HSQ.MemberCard.ClassIcon(tex, class) end
    row.color = classColor(class)
  else
    row.icon = fallback
  end
  return row
end

local picture = W.Picture

-- The painting behind a page: the scene its owner chose (a town plate is 3:2, a
-- dungeon or raid plate 2:1). In the plain look: the game's own loading screen
-- the page names.
local function sceneArt(page)
  local key = type(page) == "table" and type(page.scene) == "string" and page.scene or Pages.DefaultScene()
  local path, l, r, t, b = Pages.SceneTexture(key)
  if path then
    return { path = path, l = l, r = r, t = t, b = b, natural = key:sub(1, 5) == "town:" and 1.5 or 2 }
  end
  local bg = Pages.BACKGROUNDS[1]
  for _, x in ipairs(Pages.BACKGROUNDS) do
    if type(page) == "table" and x.key == page.bg then bg = x end
  end
  return { path = bg.path, l = 0, r = 1, t = 0, b = 1, natural = 4 / 3 }
end

-- The first line of someone's about-me.
local function firstLine(page)
  local bio = type(page) == "table" and type(page.bio) == "string" and page.bio or ""
  return Util.Trim(bio:match("^[^\r\n]*") or "")
end

-- Has the player written anything on their own page yet?
local function written(page)
  if firstLine(page) ~= "" or (page.bio or "") ~= "" then return true end
  for _, b in ipairs(page.blocks or {}) do
    if b.type == "text" and (b.text or "") ~= "" then return true end
    if b.type == "showcase" and #(b.items or {}) > 0 then return true end
  end
  return false
end

-- Open my page with its editor beside it.
local function editMine()
  HSQ.SocialPage:Show(HSQ.Members.me)
  HSQ.SocialPage:Editor()
end

---------------------------------------------------------------------------
-- What the tabs show
---------------------------------------------------------------------------
-- Friends:All() with what the roster and shared character sheets add, people
-- who are online first.
local function friendRows()
  local rows = Friends:All()
  local guild = HSQ.DB:GuildKey()
  for _, r in ipairs(rows) do
    local m = r.name and HSQ.Members:Get(r.name)
    r.member = m ~= nil and r.name or nil -- (a name: pointing at the row shows their hover card)
    r.class = r.class or classOf(r.name)
    if m then
      r.level = r.level or m.level
      r.online = r.online or m.online
      if m.online then r.area = r.area or m.zone end
      r.seen = r.seen or m.lastSeen
      r.guild = r.guild or guild
    end
    r.online = r.online and true or false
    r.addon = r.addon and true or false
    r.hasPage = r.name ~= nil and (r.addon or r.member ~= nil or Pages:CachedCopy(r.name) ~= nil)
  end
  table.sort(rows, function(a, b)
    if a.online ~= b.online then return a.online end
    if a.addon ~= b.addon then return a.addon end
    local an, bn = a.name or a.tag or "", b.name or b.tag or ""
    if an ~= bn then return an < bn end
    return tostring(a.key) < tostring(b.key)
  end)
  return rows
end

-- How long ago, short: "Today", "1 day ago", "5 days ago". Empty when not known.
local function agoShort(seen)
  if type(seen) ~= "number" or seen <= 0 then return "" end
  local days = math.floor((Util.Now() - seen) / DAY)
  if days <= 0 then return L["Today"] end
  return Util.Plural(days, L["1 day ago"], L["%d days ago"])
end

-- The right-hand side of a friend's row: "Online" or how long ago, a small mark
-- when they run Hearthsquare (only what the addon already knows: nothing when
-- it does not), and their guild under that.
function Camp.FriendRight(r)
  local status
  if r.online or r.elsewhere then status = L["Online"]
  else status = agoShort(r.seen) end
  if r.addon then
    local mark = icon("handshake", "INV_Misc_GroupNeedMore")
    status = "|T" .. mark .. ":12:12|t " .. status
  end
  if r.guild and r.guild ~= "" then return status .. "\n" .. Camp.Cut(r.guild, 22) end
  return status
end

-- The words for kudos folded into one line: "Kelvin, Mornor and 3 others gave you kudos".
-- names: the givers, newest first, each once.
function Camp.KudosLine(names)
  local n = #names
  if n <= 0 then return "" end
  if n == 1 then return string.format(L["%s gave you kudos"], names[1]) end
  if n == 2 then return string.format(L["%s and %s gave you kudos"], names[1], names[2]) end
  local others = Util.Plural(n - 2, L["1 other"], L["%d others"])
  return string.format(L["%s, %s and %s gave you kudos"], names[1], names[2], others)
end

-- Whole characters only (a name or guild with accents is never cut in half).
function Camp.Cut(text, chars)
  text = tostring(text or "")
  if Util.Chars(text) <= chars then return text end
  local n, stop = 0, #text
  for i = 1, #text do
    local byte = text:byte(i)
    if byte < 128 or byte >= 192 then
      n = n + 1
      if n > chars - 1 then stop = i - 1; break end
    end
  end
  return text:sub(1, stop) .. "..."
end

-- Where a friend is, or when they were last around.
local function whereLine(r, withLevel)
  if r.online then
    local parts = {}
    if withLevel and r.level then parts[#parts + 1] = L["Level"] .. " " .. r.level end
    if not withLevel then parts[#parts + 1] = L["Online"] end
    if r.area then parts[#parts + 1] = r.area end
    if #parts == 0 then parts[1] = L["Online"] end
    return table.concat(parts, DOT)
  end
  if r.elsewhere then return L["On Battle.net, not in the game"] end
  return offlineLine(r.seen)
end

-- The grey line of a friend's row. Offline friends say who they are here (the right side says when
-- they were last around).
function Camp.FriendLine(r)
  if r.online or r.elsewhere then return whereLine(r, true) end
  local who = whoLine(r.level, r.class)
  if who ~= "" then return who end
  return whereLine(r, true)
end

-- The small line on an album card: "Level 60 Mage, 12 kudos" (whatever is known).
function Camp.CardMeta(e)
  local kudos = type(e.page) == "table" and tonumber(e.page.kudos) or 0
  local parts = {}
  if e.who and e.who ~= "" then parts[#parts + 1] = e.who end
  parts[#parts + 1] = string.format(L["%d kudos"], kudos or 0)
  return table.concat(parts, DOT)
end

-- The pages this computer holds a copy of (never your own, never a member's who
-- asked to keep their page private), most recently updated first.
local function albumEntries()
  local out = {}
  local acc = HSQ.DB:Account()
  local me = HSQ.Members.me
  for name, c in pairs(acc and acc.pages or {}) do
    if name ~= me and type(c) == "table" and type(c.page) == "table" and not HSQ.Privacy:Asked(name, "page") then
      local updated = (type(c.pt) == "number" and c.pt > DAY) and c.pt or c.t or 0
      out[#out + 1] = { name = name, page = c.page, updated = updated, seen = c.seen or c.t or 0, via = c.via }
    end
  end
  table.sort(out, function(a, b)
    if a.updated ~= b.updated then return a.updated > b.updated end
    return a.name < b.name
  end)
  return out
end

-- Notes and kudos left on my page, newest first. (Kudos are remembered by day.)
local function guestbookEntries(page)
  local out = {}
  for i, n in ipairs(page.guestbook or {}) do
    if type(n) == "table" and type(n.from) == "string" then
      out[#out + 1] = { kind = "note", from = n.from, body = tostring(n.text or ""), t = tonumber(n.t) or 0, order = i }
    end
  end
  for key in pairs(HSQ.DB.char.kudosDay or {}) do
    local from, day = tostring(key):match("^(.-):(%d+)$")
    if from and from ~= "" then
      out[#out + 1] = { kind = "kudos", from = from, t = tonumber(day) * DAY + DAY / 2, order = 0 }
    end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    if a.kind ~= b.kind then return a.kind == "note" end
    if a.from ~= b.from then return a.from < b.from end
    return a.order < b.order
  end)
  return out
end

---------------------------------------------------------------------------
-- The banner chooser: a painting from the list, or a picture of your own
---------------------------------------------------------------------------
local chooser
local function bannerChooser()
  if chooser then return chooser end
  local d = CreateFrame("Frame", "HearthsquareBannerChooser", UIParent, "BackdropTemplate")
  d:SetSize(470, 392)
  d:SetPoint("CENTER", 0, 40)
  W.Stack(d, "card")
  d:EnableMouse(true)
  W.DialogBackdrop(d)
  W.Dim(d)
  table.insert(UISpecialFrames, "HearthsquareBannerChooser")
  d.title = W.Text(d, L["Choose a banner"], "GameFontNormalLarge")
  d.title:SetPoint("TOPLEFT", 22, -18)
  d.preview = picture(d, 18)
  d.preview:SetPoint("TOPLEFT", 22, -48)
  d.preview:SetSize(426, 150)

  local function chosen()
    if d.pick.value == Pages.OWN_BANNER then
      local file = Pages.BannerFile(d.file:GetText() or "")
      return file and ("file:" .. file) or nil
    end
    return d.pick.value
  end
  function d:Preview()
    local own = self.pick.value == Pages.OWN_BANNER
    self.file:SetShown(own)
    if self.file.label then self.file.label:SetShown(own) end
    self.help:SetShown(own)
    local key = chosen()
    self.preview:SetArt(key and Pages.BannerArt(key) or nil, 426, 150)
    self.use:SetEnabledWhy(key ~= nil, L["Choose a picture first."])
    self.key = key
  end

  d.pick = W.Dropdown(d, 300, { { value = Pages.DEFAULT_BANNER, label = "Friends' Hearth" } }, function() d:Preview() end)
  d.pick:SetPoint("TOPLEFT", d.preview, "BOTTOMLEFT", 0, -26)
  W.Label(d, L["Banner"], d.pick)
  d.file = W.EditBox(d, 300)
  d.file:SetPoint("TOPLEFT", d.pick, "BOTTOMLEFT", 0, -24)
  if d.file.SetMaxLetters then d.file:SetMaxLetters(64) end
  W.Label(d, L["File name"], d.file)
  d.file:SetScript("OnTextChanged", function() d:Preview() end)
  d.help = wrapped(d, "GameFontHighlightSmall")
  d.help:SetPoint("TOPLEFT", d.file, "BOTTOMLEFT", 2, -8)
  d.help:SetWidth(424)
  d.help:SetText(L["Put a .tga or .blp picture (1024 x 512 works best) in the folder Interface\\AddOns\\HearthsquareBanners, restart the game, then type its file name here. Only you see it. A green box means the game can't find the file."])
  d.use = W.Button(d, L["Use this banner"], 150, function()
    if d.key and Pages.SetBanner(d.key) then d:Hide() end
  end, "crimson")
  d.use:SetPoint("BOTTOMRIGHT", -20, 18)
  d.close = W.Button(d, L["Close"], 100, function() d:Hide() end, "stone")
  d.close:SetPoint("RIGHT", d.use, "LEFT", -6, 0)
  d:SetScript("OnHide", function() W.CloseDropdown() end)

  -- Open on the banner in use: the paintings by name, "My own picture" last.
  function d:Open()
    local options = {}
    for _, s in ipairs(Pages.Scenes()) do options[#options + 1] = { value = s.key, label = s.label } end
    options[#options + 1] = { value = Pages.OWN_BANNER, label = "My own picture" }
    local now = Pages.Banner()
    local file = now:match("^file:(.+)$")
    self.file:SetText(file or "")
    self.pick.value = file and Pages.OWN_BANNER or now
    self.pick:SetOptions(options)
    self:Show()
    self:Preview()
  end
  chooser = d
  return d
end
HSQ.FriendsBannerChooser = bannerChooser

---------------------------------------------------------------------------
-- Friends: the banner, the numbers, everyone on your friends lists, the
-- picked friend and your own page
---------------------------------------------------------------------------
local DETAIL_H = 216

local function campTab(f)
  local pickedKey, picked        -- the friend in the details card
  local rows = {}                -- friendRows(), set by Refresh
  local page                     -- my own page
  local blank = false            -- nothing written on it yet
  local noteCount = 0

  -- the painted banner with what this place is for (a plain line without the Hearthsquare look)
  local banner = picture(f, 24, "GameFontHighlight", "LEFT")
  -- each player picks the banner that suits them (seen by them alone)
  local change = W.Button(banner, L["Change banner"], 130, function() bannerChooser():Open() end, "stone")
  change:SetPoint("TOPRIGHT", banner, "TOPRIGHT", -6, -6)
  W.AttachHelp(change, L["Change banner"], L["Choose a painting from the list, or use a picture of your own. Only you see your banner."])
  local intro = W.Text(f, "", "GameFontHighlight")
  intro:SetPoint("TOPLEFT", 4, 0)
  intro:SetPoint("RIGHT", f, "RIGHT", -4, 0)
  intro:SetWordWrap(false)

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Friends online"]),
    W.StatTile(f, icon("handshake", "INV_Misc_GroupNeedMore"), L["With Hearthsquare"]),
    W.StatTile(f, icon("book", "INV_Misc_Book_09"), L["Album pages"]),
    W.StatTile(f, icon("star", "Spell_Holy_SurgeOfLight"), L["Kudos"]),
    W.StatTile(f, icon("quill", "INV_Feather_05"), L["Guestbook notes"]),
  }
  local fourTiles = { tiles[1], tiles[2], tiles[3], tiles[4] }
  local tileW = 150

  -- everyone on your friends lists
  local listCard = W.Card(f, L["Friends"])
  local list = W.RichList(listCard.body, 40)
  list.rightWidth = 144 -- (a guild name of 22 letters on one line)
  fill(list, listCard.body, 44)
  local search = W.SearchBox(listCard, 150, L["Search friends"], function() f:Refresh() end)
  search:SetPoint("TOPRIGHT", listCard, "TOPRIGHT", -12, -7)
  listCard.title:SetPoint("RIGHT", search, "LEFT", -8, 0)
  listCard.title:SetWordWrap(false)
  local hello = W.Button(listCard.body, L["Look for friends"], 150, function()
    Friends:Request()
    Friends:Hello()
  end, "stone")
  hello:SetPoint("BOTTOMLEFT", 0, 0)
  W.AttachHelp(hello, L["Look for friends"], L["Asks your online friends whether they use Hearthsquare."])

  -- the picked friend
  local detail = W.Card(f, " ")
  local close = W.Button(detail, L["Close"], 70, function() pickedKey = nil; f:Refresh() end, "quiet")
  close:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -12, -7)
  detail.title:SetPoint("RIGHT", close, "LEFT", -8, 0)
  detail.title:SetWordWrap(false)
  local db = detail.body
  local face = db:CreateTexture(nil, "ARTWORK")
  face:SetSize(36, 36)
  face:SetPoint("TOPLEFT", 0, 0)
  local who = W.Text(db, "", "GameFontHighlight")
  who:SetPoint("TOPLEFT", face, "TOPRIGHT", 8, -2)
  who:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  who:SetWordWrap(false)
  local where = W.Text(db, "", "GameFontDisableSmall")
  where:SetPoint("BOTTOMLEFT", face, "BOTTOMRIGHT", 8, 2)
  where:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  where:SetWordWrap(false)
  local facts = wrapped(db)
  facts:SetPoint("TOPLEFT", face, "BOTTOMLEFT", 0, -8)
  facts:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, 62)
  local pageBtn = W.Button(db, L["See their page"], 140, function()
    if picked and picked.name then HSQ.SocialPage:Show(picked.name) end
  end, "crimson")
  local whisper = W.Button(db, L["Whisper"], 100, function()
    if not picked then return end
    if picked.name then
      Util.Whisper(picked.name)
    elseif picked.bnName and _G.ChatFrameUtil and type(_G.ChatFrameUtil.SendBNetTell) == "function" then
      pcall(_G.ChatFrameUtil.SendBNetTell, picked.bnName)
    end
  end, "stone")
  local invite = W.Button(db, L["Invite"], 100, function()
    if picked and picked.name then HSQ.Officer:Invite(picked.name, false) end
  end, "stone")

  -- your own page: a preview, or an invitation to write it
  local mine = W.Card(f, L["Your page"])
  local mb = mine.body
  local thumb = picture(mb)
  thumb:SetPoint("TOPLEFT", 0, 0)
  thumb:EnableMouse(true)
  thumb:SetScript("OnMouseUp", function() HSQ.SocialPage:Show(HSQ.Members.me) end)
  local counts = W.Text(mb, "", "GameFontNormalSmall")
  counts:SetWordWrap(false)
  local about = wrapped(mb)
  local notes = W.RichList(mb, 36)
  notes.rightWidth = 50
  notes.emptyText = L["No guestbook notes yet."]
  local edit = W.Button(mb, L["Edit my page"], 130, editMine, "crimson")
  local open = W.Button(mb, L["See my page as others do"], 200, function() HSQ.SocialPage:Show(HSQ.Members.me) end, "stone")
  local empty = CreateFrame("Frame", nil, mb)
  local emptyHead = W.Header(empty, L["Your page is still blank"])
  emptyHead:SetJustifyH("CENTER")
  emptyHead:SetWordWrap(false)
  local emptyText = wrapped(empty, "GameFontHighlight")
  emptyText:SetJustifyH("CENTER")
  emptyText:SetText(L["Pick a scene, say who you are and show your best loot. Guildmates and friends see it when they click your name."])
  local design = W.Button(empty, L["Design your page"], 180, editMine, "crimson")
  HSQ.Help:Anchor("friends.camp.banner", banner)
  HSQ.Help:Anchor("friends.camp.change", change)
  HSQ.Help:Anchor("friends.camp.tiles", tiles[1], tiles[5])
  HSQ.Help:Anchor("friends.camp.list", listCard)
  HSQ.Help:Anchor("friends.camp.search", search)
  HSQ.Help:Anchor("friends.camp.hello", hello)
  HSQ.Help:Anchor("friends.camp.detail", detail)
  HSQ.Help:Anchor("friends.camp.mine", mine)
  HSQ.Help:Anchor("friends.camp.edit", edit)
  HSQ.Help:Anchor("friends.camp.open", open)

  local function bannerArt() return Pages.BannerArt(Pages.Banner()) end

  -- inside the details card: the page button over Whisper and Invite
  local function arrangeDetail(bw)
    local shown = picked ~= nil and picked.hasPage
    local half = math.floor((bw - 6) / 2)
    pageBtn:ClearAllPoints()
    pageBtn:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 30)
    pageBtn:SetWidth(math.max(10, bw))
    whisper:ClearAllPoints()
    whisper:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 0)
    whisper:SetWidth(math.max(10, half))
    invite:ClearAllPoints()
    invite:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", half + 6, 0)
    invite:SetWidth(math.max(10, bw - half - 6))
    facts:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, shown and 62 or 32)
  end

  -- inside "Your page": the scene and about-me on top, the latest notes, the buttons
  local function arrangeMine(bw, bh)
    local editW, openW = natural(edit), natural(open)
    local side = blank or (editW + openW + 6 <= bw)
    local buttons = side and 24 or 54
    edit:ClearAllPoints(); open:ClearAllPoints()
    if blank then
      open:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 0)
      open:SetWidth(math.min(openW, math.max(10, bw)))
    elseif side then
      edit:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 0)
      edit:SetWidth(editW)
      open:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", editW + 6, 0)
      open:SetWidth(openW)
    else
      edit:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 30)
      edit:SetWidth(math.max(10, bw))
      open:SetPoint("BOTTOMLEFT", mb, "BOTTOMLEFT", 0, 0)
      open:SetWidth(math.max(10, bw))
    end
    local room = bh - buttons - 10 -- what's left above the buttons
    -- the empty state sits in the middle of that room
    place(empty, mb, 0, 0, bw, room)
    emptyText:SetWidth(math.max(40, bw - 8))
    local lines = emptyText:GetStringHeight()
    if type(lines) ~= "number" then lines = 48 end
    local stack = 18 + 8 + lines + 12 + 24
    local y = math.max(0, math.floor((room - stack) / 2))
    emptyHead:ClearAllPoints()
    emptyHead:SetPoint("TOP", empty, "TOP", 0, -y)
    emptyHead:SetWidth(math.max(40, bw - 8))
    emptyText:ClearAllPoints()
    emptyText:SetPoint("TOP", emptyHead, "BOTTOM", 0, -8)
    design:ClearAllPoints()
    design:SetPoint("TOP", emptyText, "BOTTOM", 0, -12)
    design:SetWidth(math.min(math.max(10, bw), math.max(160, natural(design))))
    -- the preview: the scene never takes more than half the room
    local th = math.max(40, math.min(150, math.floor(bw * 0.4 / 1.5), math.floor(room * 0.5)))
    local tw = math.floor(th * 1.5)
    thumb:SetSize(tw, th)
    thumb:SetArt(sceneArt(page), tw, th, nil, classOf(HSQ.Members.me))
    counts:ClearAllPoints()
    counts:SetPoint("TOPLEFT", mb, "TOPLEFT", tw + 10, -1)
    counts:SetWidth(math.max(10, bw - tw - 10))
    about:ClearAllPoints()
    about:SetPoint("TOPLEFT", mb, "TOPLEFT", tw + 10, -18)
    about:SetSize(math.max(10, bw - tw - 10), math.max(10, th - 18))
    notes:ClearAllPoints()
    notes:SetPoint("TOPLEFT", mb, "TOPLEFT", 0, -(th + 8))
    notes:SetPoint("BOTTOMRIGHT", mb, "BOTTOMRIGHT", 0, buttons + 22)
    local listRoom = room - th - 8 - 12
    -- one note needs a row; "no notes yet" needs room for its line
    notes:SetShown(not blank and listRoom >= (noteCount > 0 and 36 or 72))
    fitEmpty(notes, bw)
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    page = page or Pages:Mine()
    -- the banner (thinner in small windows)
    local art = bannerArt()
    local top
    banner:SetShown(art ~= nil)
    intro:SetShown(art == nil)
    if art then
      local bh = h < 460 and 56 or math.min(180, math.floor(h * 0.22))
      place(banner, f, 0, 0, w, bh)
      banner:SetArt(art, w, bh, L["Everyone you play with, in the guild and beyond it, and the pages they made."])
      top = bh + GAP
    else
      top = 16 + GAP
    end
    -- the numbers: small windows give their room to the cards, narrow ones show four
    local tilesOn = h >= 430
    local five = w >= 860
    for i, t in ipairs(tiles) do t:SetShown(tilesOn and (five or i <= 4)) end
    if tilesOn then
      local row = five and tiles or fourTiles
      W.LayoutTiles(f, row, GAP, top)
      tileW = math.floor((w - GAP * (#row - 1)) / #row)
      top = top + TILE_H + GAP
    end
    local rest = math.max(120, h - top)
    local leftW = math.floor((w - GAP) * 0.56)
    local rightW = w - leftW - GAP
    place(listCard, f, 0, top, leftW, rest)
    search:SetWidth(math.max(80, math.min(200, leftW - 170)))
    fitEmpty(list, leftW - 24)
    -- beside the list: your page, and the picked friend above it (or instead of it when there's no room for both)
    local x = leftW + GAP
    local mineH = rest
    local both = picked ~= nil and rest >= DETAIL_H + GAP + 190
    if picked and both then
      place(detail, f, x, top, rightW, DETAIL_H)
      mineH = rest - DETAIL_H - GAP
      place(mine, f, x, top + DETAIL_H + GAP, rightW, mineH)
    elseif picked then
      place(detail, f, x, top, rightW, rest)
    else
      place(mine, f, x, top, rightW, rest)
    end
    detail:SetShown(picked ~= nil)
    mine:SetShown(picked == nil or both)
    arrangeDetail(rightW - 24)
    arrangeMine(rightW - 24, mineH - 46)
  end
  f:SetScript("OnSizeChanged", layout)
  HSQ:On("BANNER_CHANGED", layout)
  f.banner, f.changeBanner = banner, change

  local function pick(key)
    pickedKey = (pickedKey ~= key) and key or nil -- clicking the picked friend again lets go
    f:Refresh()
  end

  function f:Refresh()
    rows = friendRows()
    self.rows = rows
    picked = nil
    for _, r in ipairs(rows) do if r.key == pickedKey then picked = r end end
    if not picked then pickedKey = nil end
    page = Pages:Mine()
    blank = not written(page)
    noteCount = #(page.guestbook or {})
    layout()
    intro:SetText(L["Everyone you play with, in the guild and beyond it, and the pages they made."])

    -- the numbers
    local online, addon = 0, 0
    for _, r in ipairs(rows) do
      if r.online then online = online + 1 end
      if r.addon then addon = addon + 1 end
    end
    tiles[1]:Set(#rows > 0 and (online .. " / " .. #rows) or 0)
    tiles[2]:Set(addon, tileW >= 160 and L["With Hearthsquare"] or L["Hearthsquare"])
    tiles[3]:Set(#albumEntries())
    tiles[4]:Set(page.kudos or 0)
    tiles[5]:Set(noteCount)

    -- the list
    local query = Util.Trim(search:GetText() or ""):lower()
    local data = {}
    local people, chat = icon("people", "INV_Misc_GroupNeedMore"), icon("chat", "INV_Misc_GroupNeedMore")
    for _, r in ipairs(rows) do
      local label = r.name or r.tag or "?"
      local hay = (label .. " " .. (r.guild or "") .. " " .. (r.tag or "")):lower()
      if query == "" or hay:find(query, 1, true) then
        local key = r.key
        local row = person({
          title = label, line = Camp.FriendLine(r), right = Camp.FriendRight(r), selected = key == pickedKey,
          onClick = function() pick(key) end,
        }, r.name, r.class, r.via == "bn" and chat or people)
        -- a friend who is not a guildmate has no hover card: say what the small mark means
        if r.addon and not r.member then row.tooltip = { title = label, body = L["Uses Hearthsquare"] } end
        data[#data + 1] = row
      end
    end
    if #rows == 0 then
      list.emptyText = L["Your friends list is empty. Add friends in the game's Friends window and they show up here."]
    else
      list.emptyText = L["No friend matches your search."]
    end
    list:SetData(data)
    strongSelect(list)
    fitEmpty(list)

    -- the picked friend
    if picked then
      local r = picked
      local label = r.name or r.tag or "?"
      detail:SetTitle(coloredName(label, r.class))
      if r.class then
        HSQ.MemberCard.ClassIcon(face, r.class)
      else
        face:SetTexCoord(0, 1, 0, 1)
        face:SetTexture(r.via == "bn" and chat or people)
      end
      local line = whoLine(r.level, r.class)
      who:SetText(line ~= "" and line or (r.via == "bn" and "Battle.net" or L["Friends list"]))
      where:SetText(whereLine(r, false))
      local gold = Theme:PageHex("heading")
      local lines = {}
      local guild = r.guild or (r.addon and L["no guild"]) or nil
      if guild then lines[#lines + 1] = gold .. L["Guild"] .. ":|r " .. guild end
      lines[#lines + 1] = r.addon and L["Uses Hearthsquare"] or L["Hearthsquare not seen yet"]
      lines[#lines + 1] = gold .. L["Friend via"] .. ":|r " .. (r.via == "bn" and "Battle.net" or L["Friends list"])
      if r.note then lines[#lines + 1] = gold .. L["Note"] .. ":|r " .. r.note end
      facts:SetText(table.concat(lines, "\n"))
      pageBtn:SetShown(r.hasPage and true or false)
      local tell = r.name ~= nil or (r.bnName ~= nil and _G.ChatFrameUtil ~= nil and type(_G.ChatFrameUtil.SendBNetTell) == "function")
      whisper:SetEnabledWhy(tell, L["The game gives no way to whisper this friend from here."])
      invite:SetEnabledWhy(r.name ~= nil, L["Only possible when this friend's character name is known."])
    end

    -- your page
    empty:SetShown(blank)
    edit:SetShown(not blank)
    thumb:SetShown(not blank); counts:SetShown(not blank); about:SetShown(not blank)
    if not blank then
      counts:SetText(string.format(L["%d kudos"], page.kudos or 0) .. DOT .. HSQ.Util.Plural(noteCount, L["1 note"], L["%d notes"]))
      local bio = firstLine(page)
      about:SetText(bio ~= "" and (page.bio or "") or L["No \"About me\" text yet."])
      local noteRows = {}
      local quill = icon("quill", "INV_Feather_05")
      for i, n in ipairs(page.guestbook or {}) do
        if i > 8 then break end
        local from = n.from
        noteRows[#noteRows + 1] = person({
          title = from, line = n.text, right = n.t and date("%d %b", n.t) or "",
          tooltip = { title = from, body = n.text },
          onClick = function() HSQ.SocialPage:Show(from) end,
        }, from, nil, quill)
      end
      notes:SetData(noteRows)
      fitEmpty(notes)
    end
  end
end

---------------------------------------------------------------------------
-- Pages: an album of the pages this computer holds
---------------------------------------------------------------------------
local WEEK = 7 * DAY
local ALBUM_FILTERS = {
  { value = "all", label = "All pages" }, { value = "guild", label = "Guildmates" },
  { value = "friends", label = "Friends" }, { value = "visited", label = "Recently visited" },
}

local function pagesTab(f)
  local filter = "all"
  local shown = {}     -- the entries in the gallery, in order

  local tiles = {
    W.StatTile(f, icon("book", "INV_Misc_Book_09"), L["Album pages"]),
    W.StatTile(f, icon("shield", "INV_Shield_06"), L["Guildmates"]),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Friends"]),
    W.StatTile(f, icon("star", "Spell_Holy_SurgeOfLight"), L["New this week"]),
  }

  -- the album, with its filter and search on the first line (at the left, where the eye starts)
  local card = W.Card(f, L["Album"])
  local pickFilter = W.Cycle(card.body, 150, ALBUM_FILTERS, function(v) filter = v; f:Refresh() end)
  pickFilter:SetPoint("TOPLEFT", card.body, "TOPLEFT", 0, 0)
  local search = W.SearchBox(card.body, 180, L["Search pages"], function() f:Refresh() end)
  search:SetPoint("LEFT", pickFilter, "RIGHT", 6, 0)
  local scroll = quietScroll(card.body)
  scroll:SetPoint("TOPLEFT", 0, -32)
  scroll:SetPoint("BOTTOMRIGHT", -BAR, 0)
  HSQ.Help:Anchor("friends.pages.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("friends.pages.search", search)
  HSQ.Help:Anchor("friends.pages.filter", pickFilter)
  HSQ.Help:Anchor("friends.pages.album", card)

  -- nothing to show: a sketch and a line saying how pages get here
  local none = CreateFrame("Frame", nil, card.body)
  none:SetAllPoints()
  none.sketch = none:CreateTexture(nil, "ARTWORK")
  none.sketch:SetSize(96, 96)
  none.sketch:SetPoint("CENTER", 0, 30)
  none.sketch:SetAlpha(0.85)
  none.words = wrapped(none, "GameFontDisable")
  none.words:SetJustifyH("CENTER")
  none.words:SetPoint("TOP", none.sketch, "BOTTOM", 0, -6)

  local cells = {}
  local function cell(i)
    local b = cells[i]
    if b then return b end
    b = CreateFrame("Button", nil, scroll.child)
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(HSQ.Skin:Role("wash"))
    b.pic = picture(b)
    b.pic:SetPoint("TOPLEFT", 4, -4)
    b.name = W.Text(b, "", "GameFontNormal")
    b.name:SetPoint("TOPLEFT", b.pic, "BOTTOMLEFT", 0, -5)
    b.name:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.name:SetWordWrap(false)
    b.when = W.Text(b, "", "GameFontDisableSmall")
    b.when:SetPoint("BOTTOMLEFT", 4, 4)
    b.when:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.when:SetWordWrap(false)
    -- class and level, and the kudos this page has
    b.meta = W.Text(b, "", "GameFontNormalSmall")
    b.meta:SetPoint("TOPLEFT", b.name, "BOTTOMLEFT", 0, -2)
    b.meta:SetPoint("RIGHT", b, "RIGHT", -4, 0)
    b.meta:SetWordWrap(false)
    b.about = wrapped(b)
    b.about:SetPoint("TOPLEFT", b.meta, "BOTTOMLEFT", 0, -3)
    b.about:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 19)
    b:SetScript("OnClick", function(self)
      if self.entry then HSQ.SocialPage:Show(self.entry.name) end
    end)
    b:SetScript("OnEnter", function(self)
      local e = self.entry
      if not e then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(e.name, 1, 0.82, 0)
      if e.who ~= "" then GameTooltip:AddLine(e.who, 1, 1, 1) end
      local bio = type(e.page.bio) == "string" and e.page.bio or ""
      if bio ~= "" then GameTooltip:AddLine(bio, 1, 1, 1, true) end
      if e.via then GameTooltip:AddLine(string.format(L["copy shared by %s"], e.via), 0.7, 0.7, 0.7, true) end
      GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    cells[i] = b
    return b
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- small windows give the tiles' room to the album
    local tilesOn = h >= 430
    for _, t in ipairs(tiles) do t:SetShown(tilesOn) end
    local top = 0
    if tilesOn then
      W.LayoutTiles(f, tiles, GAP, 0)
      top = TILE_H + GAP
    end
    place(card, f, 0, top, w, h - top)
    search:SetWidth(math.max(100, math.min(220, math.floor(w * 0.3))))
    none.words:SetWidth(math.max(40, math.min(420, w - 60)))

    -- the gallery: three cards in a row, more only when the window is wide
    local sw = w - 24 - BAR
    local cols = math.max(3, math.floor((sw + 8) / 260))
    local tw = math.max(40, math.floor((sw - 8 * (cols - 1)) / cols))
    local ph = math.min(190, math.floor((tw - 8) / 2))
    local th = ph + 92
    for i, e in ipairs(shown) do
      local b = cell(i)
      place(b, scroll.child, ((i - 1) % cols) * (tw + 8), math.floor((i - 1) / cols) * (th + 8), tw, th)
      b.pic:SetSize(tw - 8, ph)
      b.pic:SetArt(sceneArt(e.page), tw - 8, ph, e.online and L["Online"] or nil, e.class)
    end
    local rows = math.ceil(#shown / cols)
    scroll.child:SetHeight(math.max(10, rows * (th + 8) - 8))
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    local now = Util.Now()
    local all = albumEntries()
    -- who's a friend (asked once, not once a page)
    local friend = {}
    for _, r in ipairs(Friends:All()) do if r.name then friend[r.name] = true end end
    local guildmates, friends, fresh = 0, 0, 0
    for _, e in ipairs(all) do
      local m = HSQ.Members:Get(e.name)
      e.member, e.friend, e.online = m ~= nil and e.name or nil, friend[e.name] == true, m ~= nil and m.online == true
      e.class = classOf(e.name)
      local gear = HSQ.Gear:Get(e.name)
      e.level = (m and m.level) or (gear and gear.level)
      e.who = whoLine(e.level, e.class)
      if e.member then guildmates = guildmates + 1 end
      if e.friend then friends = friends + 1 end
      if now - e.updated <= WEEK then fresh = fresh + 1 end
    end
    tiles[1]:Set(#all)
    tiles[2]:Set(guildmates)
    tiles[3]:Set(friends)
    tiles[4]:Set(fresh)

    local query = Util.Trim(search:GetText() or ""):lower()
    shown = {}
    for _, e in ipairs(all) do
      local keep = filter == "all" or (filter == "guild" and e.member) or (filter == "friends" and e.friend)
        or (filter == "visited" and now - e.seen <= WEEK)
      if keep and query ~= "" then
        local bio = type(e.page.bio) == "string" and e.page.bio or ""
        keep = (e.name .. " " .. bio):lower():find(query, 1, true) ~= nil
      end
      if keep then shown[#shown + 1] = e end
    end
    if filter == "visited" then
      table.sort(shown, function(a, b)
        if a.seen ~= b.seen then return a.seen > b.seen end
        return a.name < b.name
      end)
    end
    self.rows = shown
    layout()

    for i, e in ipairs(shown) do
      local b = cell(i)
      b.entry = e
      b.name:SetText(coloredName(e.name, e.class))
      local bio = firstLine(e.page)
      b.meta:SetText(Camp.CardMeta(e))
      b.about:SetText(bio)
      if filter == "visited" then
        b.when:SetText(string.format(L["Visited %s"], date("%d %b", e.seen)))
      else
        b.when:SetText(string.format(L["Updated %s"], date("%d %b", e.updated)))
      end
      b:Show()
    end
    for i = #shown + 1, #cells do cells[i]:Hide() end

    none:SetShown(#shown == 0)
    if #shown == 0 then
      local path = HSQ.Skin and HSQ.Skin:SketchPath("book")
      none.sketch:SetShown(path ~= nil)
      if path then none.sketch:SetTexture(path) end
      if #all > 0 then
        none.words:SetText(L["No page matches."])
      elseif not HSQ.Settings:Get("downloadPages") then
        none.words:SetText(L["Downloading pages is off in your settings, so no pages are kept here."])
      else
        none.words:SetText(L["No pages in your album yet. Open a guildmate's or a friend's page and a copy is kept here."])
      end
    end
  end
end

---------------------------------------------------------------------------
-- Guestbook: the notes and kudos left on your page, newest first
---------------------------------------------------------------------------
local function guestbookTab(f)
  local tiles = {
    W.StatTile(f, icon("star", "Spell_Holy_SurgeOfLight"), L["Kudos"]),
    W.StatTile(f, icon("quill", "INV_Feather_05"), L["Guestbook notes"]),
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["Visitors"]),
    W.StatTile(f, icon("calendar", "INV_Misc_PocketWatch_01"), L["This week"]),
  }
  local card = W.Card(f, L["Guestbook"])
  local list = W.RichList(card.body, 44)
  list.rightWidth = 70
  list.emptyText = L["When someone leaves a note or kudos on your page, it shows here."]
  list.emptySketch = "book"
  list.wrapLines = true -- a folded kudos line may take two lines
  fill(list, card.body)
  local open = W.Button(card, L["See my page"], 150, function() HSQ.SocialPage:Show(HSQ.Members.me) end, "stone")
  open:SetPoint("TOPRIGHT", card, "TOPRIGHT", -12, -7)
  W.AttachHelp(open, L["See my page"], L["To remove a note, open your page's Guestbook tab and click the note."])
  card.title:SetPoint("RIGHT", open, "LEFT", -8, 0)
  card.title:SetWordWrap(false)
  HSQ.Help:Anchor("friends.guestbook.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("friends.guestbook.list", card)
  HSQ.Help:Anchor("friends.guestbook.open", open)

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- small windows give the tiles' room to the list
    local tilesOn = h >= 430
    for _, t in ipairs(tiles) do t:SetShown(tilesOn) end
    local top = 0
    if tilesOn then
      W.LayoutTiles(f, tiles, GAP, 0)
      top = TILE_H + GAP
    end
    place(card, f, 0, top, w, h - top)
    open:SetWidth(math.max(120, natural(open)))
    fitEmpty(list, w - 24)
  end
  f:SetScript("OnSizeChanged", layout)

  function f:Refresh()
    layout()
    local page = Pages:Mine()
    local entries = guestbookEntries(page)
    self.rows = entries
    local now = Util.Now()
    local visitors, seen, recent, noteCount = 0, {}, 0, 0
    local quill, star = icon("quill", "INV_Feather_05"), icon("star", "Spell_Holy_SurgeOfLight")
    local data = {}
    -- every kudos is folded into one row: who gave them (each once, newest first)
    local givers, giverSeen, kudosRow = {}, {}, nil
    for _, e in ipairs(entries) do
      if not seen[e.from] then seen[e.from] = true; visitors = visitors + 1 end
      if e.t > 0 and now - e.t <= WEEK then recent = recent + 1 end
      local from = e.from
      if e.kind == "note" then
        local row = { title = from, right = e.t > 0 and date("%d %b", e.t) or "", onClick = function() HSQ.SocialPage:Show(from) end }
        noteCount = noteCount + 1
        row.line = e.body
        row.tooltip = { title = from, body = e.body }
        person(row, from, nil, quill)
        data[#data + 1] = row
      else
        if not giverSeen[from] then giverSeen[from] = true; givers[#givers + 1] = from end
        if not kudosRow then
          local first = from
          kudosRow = { title = L["Kudos"], icon = star, right = e.t > 0 and date("%d %b", e.t) or "",
            onClick = function() HSQ.SocialPage:Show(first) end }
          data[#data + 1] = kudosRow -- (sits where the newest kudos is, among the notes)
        end
      end
    end
    if kudosRow then
      kudosRow.line = Camp.KudosLine(givers)
      kudosRow.tooltip = { title = L["Kudos"], body = table.concat(givers, ", ") }
    end
    tiles[1]:Set(page.kudos or 0)
    tiles[2]:Set(noteCount)
    tiles[3]:Set(visitors)
    tiles[4]:Set(recent)
    list:SetData(data)
    fitEmpty(list)
  end
end

---------------------------------------------------------------------------
-- People I've Met: the private book of players you have played with
-- (Social/People.lua keeps it; nothing on this tab is ever sent to anyone)
---------------------------------------------------------------------------
local PEOPLE_SORTS = { { value = "recent", label = "Most recent" }, { value = "runs", label = "Most runs" }, { value = "name", label = "Name" } }
local PEOPLE_SHOWN = { { value = "everyone", label = "Everyone" }, { value = "starred", label = "Starred only" },
  { value = "online", label = "Online now" }, { value = "black", label = "Blacklisted" } }
local PEOPLE_DETAIL_FOOT = 110 -- the note box and the rows of buttons under the automatic notes (without the friend row)
local ONLINE_DOT = "|TInterface\\FriendsFrame\\StatusIcon-Online:12:12|t "
local BLACK_RED = { 0.86, 0.2, 0.16 }   -- a blacklisted player's name in the list
local BLACK_INK = "|cffb3261e"          -- the blacklist line on the card (dark red: it stands on parchment)

local function peopleTab(f)
  local People = HSQ.People
  local BLACK_MARK = "|T" .. People.BLACK_ICON .. ":12:12|t "
  local sort, starred, onlineOnly, blackOnly = "recent", false, false, false
  local pickedName          -- the person in the details card (the first in the list until a row is clicked)
  local noteFor             -- whose note is in the note box: a redraw never overwrites what is being typed
  local remembering = true

  local tiles = {
    W.StatTile(f, icon("people", "INV_Misc_GroupNeedMore"), L["People met"]),
    W.StatTile(f, icon("calendar", "INV_Misc_PocketWatch_01"), L["Met this week"]),
    W.StatTile(f, icon("quill", "INV_Feather_05"), L["With a note"]),
    W.StatTile(f, icon("dungeon", "INV_Misc_Key_13"), L["Dungeon runs together"]),
  }

  -- remembering switched off: say so, and offer to switch it on again
  local off = W.Card(f)
  local offBtn = W.Button(off, L["Switch on"], 120, function()
    HSQ.Settings:Set("rememberPeople", true)
    f:Refresh()
  end, "crimson")
  offBtn:SetPoint("RIGHT", off, "RIGHT", -10, 0)
  W.AttachHelp(offBtn, L["Remember people I play with"], L["Switches the book on again. You can switch it off in the settings, under Privacy."])
  local offText = W.Text(off, L["Remembering is switched off. Nobody new is added to this book."], "GameFontHighlightSmall")
  offText:SetPoint("LEFT", off, "LEFT", 12, 0)
  offText:SetPoint("RIGHT", offBtn, "LEFT", -8, 0)
  offText:SetWordWrap(true)

  -- controls: search, sort, everyone or starred only
  local search = W.SearchBox(f, 240, L["Name, guild, place or note"], function() if f.Refresh then f:Refresh() end end)
  W.Label(f, L["Search"], search)
  local sortBtn = W.Cycle(f, 150, PEOPLE_SORTS, function(v) sort = v; f:Refresh() end)
  W.Label(f, L["Sort by"], sortBtn)
  local showBtn = W.Cycle(f, 150, PEOPLE_SHOWN, function(v)
    starred, onlineOnly, blackOnly = v == "starred", v == "online", v == "black"
    f:Refresh()
  end)
  W.Label(f, L["Show"], showBtn)

  -- the book
  local listCard = W.Card(f, L["People I've Met"])
  -- the card's small menu: the weighty actions live here, not beside the list
  local menu
  menu = W.Dropdown(listCard, 84, { { value = "forgetAll", label = "Forget everyone" } }, function(v)
    menu.text:SetText(L["More"])
    if v ~= "forgetAll" then return end
    W.Confirm("HSQ_PEOPLE_FORGETALL", L["Forget everyone in this book? Your notes, your stars and your blacklist are deleted too. This can't be undone."], function()
      People:ForgetAll()
      pickedName, noteFor = nil, nil
      f:Refresh()
    end)
  end)
  menu:SetPoint("TOPRIGHT", listCard, "TOPRIGHT", -12, -7)
  menu.text:SetText(L["More"])
  W.AttachHelp(menu, L["Forget everyone"], L["Deletes this whole book from your computer. To stop remembering people, switch it off in the settings, under Privacy."])
  local count = W.Text(listCard, "", "GameFontDisableSmall", "RIGHT")
  count:SetPoint("RIGHT", menu, "LEFT", -8, 0)
  listCard.title:SetPoint("RIGHT", count, "LEFT", -8, 0)
  listCard.title:SetWordWrap(false)
  local list = W.RichList(listCard.body, 40)
  local guildChars = 14 -- letters of a guild's name that a row shows; 22 once the list is wide enough
  list.rightWidth = 96
  list.rightOneLine = true -- (a guild name in capitals is wider than its letters: it ends in "...", it does not fold)
  fill(list, listCard.body, 12)
  -- the first thing on the page, under the tabs: this book is private
  local private = wrapped(f, "GameFontDisableSmall")
  private:SetWordWrap(false)
  private:SetPoint("TOPLEFT", f, "TOPLEFT", 2, 0)
  private:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  private:SetText(L["Only you see this. Nothing here is sent to anyone."])

  -- the picked person
  local detail = W.Card(f, " ")
  local starBtn = W.Button(detail, L["Add star"], 110, function()
    local rec = pickedName and People:Get(pickedName)
    if not rec then return end
    People:SetStar(pickedName, not rec.star)
    f:Refresh()
  end, "stone")
  starBtn:SetPoint("TOPRIGHT", detail, "TOPRIGHT", -12, -7)
  W.AttachHelp(starBtn, L["Star"], L["Starred people stay on top and are never forgotten. You get a notice when they join your group."])
  detail.title:SetPoint("RIGHT", starBtn, "LEFT", -8, 0)
  detail.title:SetWordWrap(false)
  local db = detail.body
  local face = db:CreateTexture(nil, "ARTWORK")
  face:SetSize(36, 36)
  face:SetPoint("TOPLEFT", 0, 0)
  local who = W.Text(db, "", "GameFontHighlight")
  who:SetPoint("TOPLEFT", face, "TOPRIGHT", 8, -2)
  who:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  who:SetWordWrap(false)
  local where = W.Text(db, "", "GameFontDisableSmall")
  where:SetPoint("BOTTOMLEFT", face, "BOTTOMRIGHT", 8, 2)
  where:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  where:SetWordWrap(false)
  -- online now, offline, or what the last check said
  -- (two lines at most: "Online: level 60, Winterspring, <Guild> (checked 2 minutes ago)" is long for a narrow card)
  local status = wrapped(db, "GameFontHighlightSmall")
  status:SetPoint("TOPLEFT", face, "BOTTOMLEFT", 0, -6)
  status:SetPoint("RIGHT", db, "RIGHT", 0, 0)
  if status.SetMaxLines then status:SetMaxLines(2) end
  local facts = wrapped(db)
  facts:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -6)
  facts:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, PEOPLE_DETAIL_FOOT)
  -- nobody to show: what this book is, or that nothing matches
  local hint = wrapped(db, "GameFontHighlight")
  hint:SetPoint("TOPLEFT", 0, -4)
  hint:SetPoint("RIGHT", db, "RIGHT", 0, 0)

  local noteBox = W.EditBox(db, 160)
  if noteBox.SetMaxLetters then noteBox:SetMaxLetters(People.NOTE_MAX) end
  local noteLabel = W.Label(db, L["Your note"], noteBox)
  local saved = W.Text(db, L["Saved"], "GameFontDisableSmall")
  saved:SetPoint("LEFT", noteLabel, "RIGHT", 8, 0)
  saved:Hide()
  local function saveNote()
    if not pickedName then return end
    People:SetNote(pickedName, noteBox:GetText() or "")
    noteFor = nil -- show the note as it was kept (trimmed, at most 200 characters)
    f:Refresh()
    saved:Show()
  end
  local save = W.Button(db, L["Save note"], 100, saveNote, "crimson")
  noteBox:SetScript("OnEnterPressed", function(self) saveNote(); self:ClearFocus() end)
  noteBox:SetScript("OnTextChanged", function(_, typed) if typed then saved:Hide() end end)
  W.AttachHelp(noteBox, L["Your note"], L["Anything that helps you remember this player. Only you see it."])
  HSQ.Help:Anchor("friends.people.tiles", tiles[1], tiles[4])
  HSQ.Help:Anchor("friends.people.search", search)
  HSQ.Help:Anchor("friends.people.list", listCard)
  HSQ.Help:Anchor("friends.people.detail", detail)
  HSQ.Help:Anchor("friends.people.note", noteBox)
  HSQ.Help:Anchor("friends.people.star", starBtn)
  local whisper = W.Button(db, L["Whisper"], 100, function()
    if pickedName then Util.Whisper(pickedName) end
  end, "stone")
  local invite = W.Button(db, L["Invite"], 100, function()
    if pickedName and HSQ.Officer then HSQ.Officer:Invite(pickedName, false) end
  end, "stone")
  local forget = W.Button(db, L["Forget this player"], 160, function()
    local name = pickedName
    if not name then return end
    local ask = People:Blacklisted(name) and L["Forget %s? Your note about them is deleted too, and they come off your blacklist."]
      or L["Forget %s? Your note about them is deleted too."]
    W.Confirm("HSQ_PEOPLE_FORGET", string.format(ask, name), function()
      People:Forget(name)
      if pickedName == name then pickedName, noteFor = nil, nil end
      f:Refresh()
    end)
  end, "quiet")
  -- the game's friends list, and "are they online?" for somebody the game says nothing about
  local addFriend = W.Button(db, L["Add friend"], 100, function()
    if pickedName and People:AddFriend(pickedName) then f:Refresh() end
  end, "stone")
  W.AttachHelp(addFriend, L["Add friend"], L["Adds this player to your friends list in the game. The game then shows you when they are online."])
  -- (a who-search is only allowed from a click: People:Check is called right here, never later)
  local check = W.Button(db, L["Check"], 100, function()
    if not pickedName then return end
    local asked, why = People:Check(pickedName)
    f:Refresh()
    if not asked and why == "wait" then status:SetText(L["One check every five seconds. Try again in a moment."]) end
  end, "stone")
  W.AttachHelp(check, L["Check if online"], L["Asks the game whether this player is online right now: one who-search for this exact player. The answer is kept until you log out."])
  -- a starred player who is not a friend: the game cannot say when they are online
  local offer = wrapped(db, "GameFontDisableSmall")
  offer:SetText(L["Add friend so you see when they are online"])
  -- somebody on my blacklist: the way off it (the way onto it is the right-click menu)
  local unblack = W.Button(db, L["Remove from blacklist"], 160, function()
    if pickedName and People:Unblacklist(pickedName) then f:Refresh() end
  end, "stone")
  W.AttachHelp(unblack, L["Blacklist"], L["Players you would rather not play with again. Only you see it. You are warned when one of them joins your group or invites you. Right-click any player to add them."])
  local parts = { face, who, where, status, facts, noteBox, noteLabel, save, whisper, invite, forget }
  local friendRow = { add = false, check = false, offer = false, black = false } -- what the picked person's card shows
  local detailW = 0

  -- inside the details card, from the bottom: Forget, Whisper and Invite, Add friend and Check
  -- (with the line that offers it), the note box with its button
  local function arrangeDetail(bw)
    if bw then detailW = bw else bw = detailW end
    local half = math.floor((bw - 6) / 2)
    forget:ClearAllPoints()
    forget:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 0)
    forget:SetWidth(math.max(10, bw))
    whisper:ClearAllPoints()
    whisper:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, 30)
    whisper:SetWidth(math.max(10, half))
    invite:ClearAllPoints()
    invite:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", half + 6, 30)
    invite:SetWidth(math.max(10, bw - half - 6))
    local y = 60
    if friendRow.add or friendRow.check then
      local both = friendRow.add and friendRow.check
      addFriend:ClearAllPoints()
      addFriend:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, y)
      addFriend:SetWidth(math.max(10, both and half or bw))
      check:ClearAllPoints()
      check:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", both and (half + 6) or 0, y)
      check:SetWidth(math.max(10, both and (bw - half - 6) or bw))
      y = y + 28
      if friendRow.offer then
        offer:ClearAllPoints()
        offer:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, y)
        offer:SetWidth(math.max(10, bw))
        y = y + 16
      end
      y = y + 2
    end
    if friendRow.black then
      unblack:ClearAllPoints()
      unblack:SetPoint("BOTTOMLEFT", db, "BOTTOMLEFT", 0, y)
      unblack:SetWidth(math.max(10, bw))
      y = y + 30
    end
    -- the note sits right under the status line, and the history under the note
    local saveW = math.max(10, math.min(math.max(90, natural(save)), math.floor(bw / 2)))
    noteBox:ClearAllPoints()
    noteBox:SetPoint("TOPLEFT", status, "BOTTOMLEFT", 0, -22)
    noteBox:SetWidth(math.max(10, bw - saveW - 6))
    save:ClearAllPoints()
    save:SetPoint("LEFT", noteBox, "RIGHT", 6, 0)
    save:SetWidth(saveW)
    facts:ClearAllPoints()
    facts:SetPoint("TOPLEFT", noteBox, "BOTTOMLEFT", 0, -12)
    facts:SetPoint("BOTTOMRIGHT", db, "BOTTOMRIGHT", 0, y + 4)
  end

  local function layout()
    local w, h = size(f)
    if not w then return end
    -- small windows give the tiles' room to the book
    local tilesOn = h >= 430
    for _, t in ipairs(tiles) do t:SetShown(tilesOn) end
    local top = 18 -- the line "Only you see this" sits at the very top
    if tilesOn then
      W.LayoutTiles(f, tiles, GAP, top)
      top = top + TILE_H + GAP
    end
    off:SetShown(not remembering)
    if not remembering then
      place(off, f, 0, top, w, 40)
      top = top + 40 + GAP
    end
    -- the controls, each under its label
    local pickW = 150
    local searchW = math.max(120, math.min(260, w - 2 * (pickW + 8)))
    search:ClearAllPoints()
    search:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(top + 17))
    search:SetWidth(searchW)
    sortBtn:ClearAllPoints()
    sortBtn:SetPoint("TOPLEFT", f, "TOPLEFT", searchW + 8, -(top + 16))
    showBtn:ClearAllPoints()
    showBtn:SetPoint("TOPLEFT", f, "TOPLEFT", searchW + 8 + pickW + 8, -(top + 16))
    top = top + 40 + GAP
    local rest = math.max(120, h - top)
    local leftW = math.floor((w - GAP) * 0.56)
    local rightW = w - leftW - GAP
    place(listCard, f, 0, top, leftW, rest)
    place(detail, f, leftW + GAP, top, rightW, rest)
    fitEmpty(list, leftW - 24)
    arrangeDetail(rightW - 24)
    local chars = leftW >= 380 and 22 or 14
    if chars ~= guildChars then
      guildChars, list.rightWidth = chars, chars == 22 and 144 or 96
      if f.Refresh and f:IsVisible() then f:Refresh() end
    end
  end
  f:SetScript("OnSizeChanged", layout)

  local function pick(name)
    pickedName = name
    f:Refresh()
  end

  -- "Scholomance, 3 days ago, 4 runs" (with the page's dots between): where we last played, when, how often
  local function rowLine(r)
    local out = {}
    local when = People.Ago(r.last)
    if r.place or r.zone then
      out[1] = r.place or r.zone
      out[2] = when
    else
      out[1] = string.format(L["Seen %s"], when)
    end
    local played
    if r.runs > 0 then played = Util.Plural(r.runs, L["1 run"], L["%d runs"])
    elseif r.groups > 0 then played = Util.Plural(r.groups, L["1 group"], L["%d groups"])
    elseif r.trades > 0 then played = Util.Plural(r.trades, L["1 trade"], L["%d trades"]) end
    out[#out + 1] = played
    -- a guildmate or a friend: the game says whether they are online, and where
    local p = r.presence
    if p and p.online then
      local now = People.Whereabouts(p.level, p.zone)
      out = { now ~= "" and string.format(L["Online: %s"], now) or L["Online"], played }
    elseif p then
      table.insert(out, 1, L["Offline"])
    end
    -- on my blacklist: said first. Somebody I never played with has nothing else to say.
    if r.black then
      if r.met == false then out = { p and p.online and out[1] or nil } end
      table.insert(out, 1, L["On your blacklist"])
    end
    return table.concat(out, DOT)
  end

  function f:Refresh()
    remembering = HSQ.Settings:Get("rememberPeople") ~= false
    layout()
    local stats = People:Stats()
    tiles[1]:Set(stats.people)
    tiles[2]:Set(stats.week)
    tiles[3]:Set(stats.notes)
    tiles[4]:Set(stats.runs)

    local rows = People:List({ text = search:GetText() or "", sort = sort, starred = starred, online = onlineOnly, black = blackOnly })
    self.rows = rows
    local picked
    for _, r in ipairs(rows) do if r.name == pickedName then picked = r end end
    if not picked then
      picked = rows[1]
      pickedName = picked and picked.name or nil
    end
    self.picked = pickedName
    if #rows == stats.people then
      count:SetText(Util.Plural(stats.people, L["1 person"], L["%d people"]))
    else
      count:SetText(string.format(L["%d of %d"], #rows, stats.people))
    end

    -- the list
    local star = HSQ.Skin and HSQ.Skin:IconPath("star")
    local mark = star and (" |T" .. star .. ":12:12|t") or ""
    local fallback = icon("people", "INV_Misc_GroupNeedMore")
    local data = {}
    for _, r in ipairs(rows) do
      local name = r.name
      local title = (r.presence and r.presence.online) and (ONLINE_DOT .. name) or name
      if r.black then title = BLACK_MARK .. title end -- the red cross: on my blacklist
      local row = person({
        name = name, title = r.star and (title .. mark) or title, line = rowLine(r), right = Camp.Cut(r.guild or "", guildChars),
        selected = name == pickedName, onClick = function() pick(name) end,
      }, name, r.class, fallback)
      if r.black then row.color, row.black = BLACK_RED, true end -- (the name in red, whatever their class)
      -- a guildmate: the guild hover card shows for them (it carries the same line and note);
      -- everybody else, and guildmates while hover cards are switched off, get the plain tooltip
      if HSQ.Members:Has(name) then row.member = name end
      local body = People:Summary(name) or ""
      if r.guild and Camp.Cut(r.guild, guildChars) ~= r.guild then body = "<" .. r.guild .. ">\n" .. body end
      if r.black and r.met ~= false then body = body .. "\n" .. People:BlackLine(name) end
      if r.note then body = body .. "\n" .. string.format(L["Your note: %s"], r.note) end
      row.tooltip = { title = name, body = body }
      data[#data + 1] = row
    end
    if stats.people == 0 then
      list.emptyText = remembering and L["Nobody yet. Join a party or a raid and the people you play with show up here."]
        or L["Nobody here. Remembering is switched off."]
    elseif starred and stats.starred == 0 then
      list.emptyText = L["Nobody has a star yet."]
    elseif blackOnly and (search:GetText() or "") == "" then
      list.emptyText = L["Nobody is on your blacklist. Right-click a player and choose Add to blacklist."]
    elseif onlineOnly and (search:GetText() or "") == "" then
      list.emptyText = L["None of your guildmates or friends in this book is online right now."]
    else
      list.emptyText = L["Nobody matches."]
    end
    list:SetData(data)
    strongSelect(list)
    fitEmpty(list)
    if menu.SetEnabled then menu:SetEnabled(stats.people > 0) end

    -- the picked person
    for _, part in ipairs(parts) do part:SetShown(picked ~= nil) end
    hint:SetShown(picked == nil)
    -- Add friend: for anybody who is not me, not a friend already and not on my
    -- blacklist. Check: for anybody the game says nothing about by itself. The
    -- offer: for a starred player who is not a friend (the player still clicks;
    -- nothing is added by itself). On my blacklist: no star, and the way off it.
    friendRow.black = picked ~= nil and picked.black ~= nil
    friendRow.add = picked ~= nil and not friendRow.black and People:CanAddFriend(picked.name)
    friendRow.check = picked ~= nil and People:CanCheck(picked.name)
    friendRow.offer = friendRow.add and picked.star and not People:Presence(picked.name) and true or false
    addFriend:SetShown(friendRow.add)
    check:SetShown(friendRow.check)
    offer:SetShown(friendRow.offer)
    unblack:SetShown(friendRow.black)
    starBtn:SetShown(picked ~= nil and not friendRow.black)
    arrangeDetail()
    self.card = { add = friendRow.add, check = friendRow.check, offer = friendRow.offer, black = friendRow.black }
    if picked then
      local onlineText, state = People:OnlineLine(picked.name)
      self.card.status, self.card.state = onlineText, state
      if state == "online" then
        onlineText = ONLINE_DOT .. onlineText
      elseif not onlineText then
        onlineText = friendRow.check and L["The game does not say whether they are online. Press Check to ask."] or ""
      end
      status:SetText(onlineText)
      local name = picked.name
      detail:SetTitle(coloredName(name, picked.class))
      if picked.class then
        HSQ.MemberCard.ClassIcon(face, picked.class)
      else
        face:SetTexCoord(0, 1, 0, 1)
        face:SetTexture(fallback)
      end
      local line = whoLine(picked.level, picked.class)
      who:SetText(line ~= "" and line or L["Player"])
      where:SetText(picked.guild and ("<" .. picked.guild .. ">") or L["Guild not seen yet"])
      local notes = People:AutoNotes(name)
      local since = People:BlackSince(name)
      if since then table.insert(notes, 1, BLACK_MARK .. BLACK_INK .. since .. "|r") end
      self.card.since = since
      facts:SetText(table.concat(notes, "\n"))
      starBtn:SetText(picked.star and L["Remove star"] or L["Add star"])
      if noteFor ~= name then
        noteFor = name
        noteBox:SetText(picked.note or "")
        saved:Hide()
      end
    else
      noteFor = nil
      saved:Hide()
      if stats.people == 0 then
        detail:SetTitle(L["How it works"])
        hint:SetText(L["Hearthsquare remembers the players you group or trade with: where you met, how often you played together and which dungeons and raids you ran. Add a note or a star to the ones worth remembering."])
      else
        detail:SetTitle(L["No match"])
        hint:SetText(L["Try another search, or show everyone."])
      end
    end
  end
end

MainWindow:RegisterSection({
  id = "friends", order = 25, icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
  -- the section's name: this label is the only place it is written
  label = "Friends' Hall", line = "Your friends and the pages they made",
  build = function(body)
    local tabs = {
      { key = "camp", label = "Friends", help = "The people you play with, and who is online." },
      { key = "pages", label = "Pages", help = "The social pages guildmates have made, to look through." },
      { key = "guestbook", label = "Guestbook", help = "Notes and kudos other players left on your page." },
    }
    local builders = { camp = campTab, pages = pagesTab, guestbook = guestbookTab }
    if HSQ.People then
      tabs[#tabs + 1] = { key = "people", label = "People I've Met" }
      builders.people = peopleTab
    end
    W.TabbedSection(body, tabs, builders, { "PAGE_UPDATED", "FRIENDS_CHANGED", "ROSTER_UPDATED", "PEOPLE_CHANGED" })
  end,
  onShow = function(body)
    Friends:Request()
    body.Refresh()
  end,
})

---------------------------------------------------------------------------
-- Tavern > Communities (the game's communities, read only)
---------------------------------------------------------------------------
local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
end

local function communitiesTab(f)
  local club
  -- (the new look: each list on its own card, with its name)
  local hall = W.Hall()
  local listCard = hall and W.Card(f, L["Communities"])
  local memberCard = hall and W.Card(f, L["Members"])
  local list = W.List(listCard and listCard.body or f, { { key = "name", label = "Community", width = 200 }, { key = "online", label = "Online", width = 60, align = "RIGHT" } })
  list:SetPoint("TOPLEFT", 0, 0)
  list:SetPoint("BOTTOMLEFT", 0, hall and 0 or 30)
  list:SetWidth(290)
  list.emptyText = L["You're not in any communities."]
  HSQ.Help:Anchor("tavern.communities.list", list)
  local members = W.List(memberCard and memberCard.body or f, { { key = "name", label = "Member", width = 140 }, { key = "status", label = "Status", width = 100 } })
  if hall then
    listCard:SetPoint("TOPLEFT", 0, 0)
    listCard:SetPoint("BOTTOMLEFT", 0, 34)
    listCard:SetWidth(290 + 24)
    memberCard:SetPoint("TOPLEFT", listCard, "TOPRIGHT", 12, 0)
    memberCard:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 34)
    members:SetAllPoints(memberCard.body)
  else
    members:SetPoint("TOPLEFT", list, "TOPRIGHT", 14, 0)
    members:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 30)
  end
  members.emptyText = L["Pick a community."]
  HSQ.Help:Anchor("tavern.communities.members", members)
  local open = W.Button(f, L["Open Communities"], 150, function() if _G.ToggleCommunitiesFrame then _G.ToggleCommunitiesFrame() end end)
  open:SetPoint("BOTTOMLEFT", 0, 0)
  HSQ.Help:Anchor("tavern.communities.open", open)
  local C = C_Club
  local function memberRows(clubId)
    local rows = {}
    local ids = C and C.GetClubMembers and call(C.GetClubMembers, clubId) or {}
    for _, id in ipairs(ids) do
      local info = call(C.GetMemberInfo, clubId, id)
      if type(info) == "table" and type(info.name) == "string" and not Util.IsSecret(info.name) then
        local online = info.presence and info.presence ~= 0 and info.presence ~= (_G.Enum and _G.Enum.ClubMemberPresence and _G.Enum.ClubMemberPresence.Offline)
        rows[#rows + 1] = { name = info.name, status = online and ("|cff40ff40" .. L["Online"] .. "|r") or L["Offline"], s = online and 0 or 1 } -- fixed color: the game's green for online
      end
    end
    table.sort(rows, function(a, b) if a.s ~= b.s then return a.s < b.s end return a.name < b.name end)
    return rows
  end
  function f:Refresh()
    local rows = {}
    local clubs = C and C.GetSubscribedClubs and call(C.GetSubscribedClubs) or {}
    for _, c in ipairs(clubs) do
      if type(c) == "table" and c.name then
        local online = 0
        for _, m in ipairs(memberRows(c.clubId)) do if m.s == 0 then online = online + 1 end end
        rows[#rows + 1] = { name = c.name, online = online, onClick = function() club = c.clubId; f:Refresh() end }
      end
    end
    list:SetData(rows)
    members:SetData(club and memberRows(club) or {})
  end
end

HSQ.TavernTabs = HSQ.TavernTabs or {}
table.insert(HSQ.TavernTabs, { key = "communities", label = "Communities", build = communitiesTab })
