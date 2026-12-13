-- The guildmate hover card: who somebody is, at a glance.
-- Point at a guildmate in any list and a card opens beside the row: the
-- painting of their page, who they are, whether they're around, four numbers,
-- their titles, what the two of you have in common today, their professions
-- and your own note about them.
--
--   HSQ.HoverCard:Show(anchorFrame, name)   opens it a moment later (so sweeping
--                                           over a list does not flicker)
--   HSQ.HoverCard:Hide()                    closes it at once
--   HSQ.HoverCard.Facts(name)               everything the card would say, as a
--                                           plain table (no frames involved)
--
-- Every block shows only what is known and true; nothing is made up. A member
-- who asked to keep a category private gets one muted line where that block
-- would be (two such lines at most), and nothing from that category.
-- The card is shown on every hover, so it is cheap: what it says about a member
-- is kept for a few seconds, the guild-wide sums behind it until the data
-- changes, and the frames are made once.
local _, HSQ = ...
local HoverCard = HSQ:NewModule("HoverCard")
local W, L, Util, Settings = HSQ.Widgets, HSQ.L, HSQ.Util, HSQ.Settings

Settings:Define({
  key = "hoverCards", category = "appearance", default = true,
  label = "Hover cards",
  help = "Shows a card about a guildmate when you point at them in a list.",
})

local WIDTH, PAD, INSET = 340, 16, 12
local CONTENT = WIDTH - 2 * PAD
local BANNER_H, ICON = 64, 40
local TILE_H, TILE_GAP = 50, 6
local TAG_H, ROW_H = 18, 18
local SIDE_GAP = 8             -- between the row and the card
local DELAY = 0.15             -- seconds between Show and the card appearing
local WATCH = 0.2              -- how often a shown card checks its row is still there
local FACTS_TTL, FACTS_MAX = 4, 60
local PLANS_TTL, UPGRADES_TTL = 60, 120
local MAX_NOTICES = 2
local TITLES_SHOWN, ALTS_SHOWN, BARS_SHOWN = 2, 3, 2
local DAY = 86400
local DOT = "  \194\183  "
local GREEN = "|cff40ff40" -- fixed color: the game's green for online
local GOLD = "|cffd4af37" -- fixed color: crest gold, the same as the crest frame on the member page

HoverCard.WIDTH, HoverCard.DELAY, HoverCard.MAX_NOTICES = WIDTH, DELAY, MAX_NOTICES

---------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------
local function clock()
  local t = GetTime and GetTime()
  return type(t) == "number" and t or 0
end

-- A text the game let us read, or nil (hidden values are never used).
local function str(v)
  if v == nil or Util.IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
  return v
end

local function num(v)
  if v == nil or Util.IsSecret(v) or type(v) ~= "number" or v ~= v then return nil end
  return v
end

-- Words typed by other players are shown as written: no color codes, pictures or links.
local function plain(text)
  if type(text) ~= "string" then return "" end
  return (text:gsub("|", "||"))
end

-- A module's method, called so that a missing module or an error inside it
-- never breaks the card: the block it would have filled simply stays empty.
local function call(moduleName, method, ...)
  local mod = HSQ[moduleName]
  local fn = type(mod) == "table" and mod[method]
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, mod, ...)
  if ok then return a, b end
  return nil
end

-- Place among a set of numbers: 1 + how many are higher (ties share a place).
local function placeIn(values, name)
  local mine = values and values[name]
  if not mine then return nil end
  local ahead, count = 0, 0
  for _, v in pairs(values) do
    count = count + 1
    if v > mine then ahead = ahead + 1 end
  end
  return ahead + 1, count
end

local function placeText(place, count)
  return place and string.format(L["#%d of %d"], place, count) or nil
end

-- How long somebody has been around: days at first, then months, then years.
local function span(seconds)
  local days = math.floor(math.max(0, seconds) / DAY)
  if days < 1 then return L["Under a day"] end
  if days < 60 then return Util.Plural(days, L["1 day"], L["%d days"]) end
  if days < 730 then return string.format(L["%d months"], math.floor(days / 30.44)) end
  return string.format(L["%d years"], math.floor(days / 365.25))
end

local function planLine(what, role)
  if role == "tank" then return string.format(L["Today: %s, as tank"], what) end
  if role == "heal" then return string.format(L["Today: %s, as healer"], what) end
  if role == "dps" then return string.format(L["Today: %s, as damage dealer"], what) end
  return string.format(L["Today: %s"], what)
end

---------------------------------------------------------------------------
-- What is kept between hovers
---------------------------------------------------------------------------
local facts, factCount = {}, 0   -- name -> { at, facts }: a few seconds each
local sums = {}                  -- guild-wide sums, until the data behind them changes
local upgrades = {}              -- crafter -> how many upgrades they can craft for me

-- name -> item level, for every member whose gear is known here. Members who
-- keep their gear private are left out: never placed, and nobody's place
-- gives their number away.
local function ilvlBoard()
  if sums.ilvl then return sums.ilvl end
  local me, out = HSQ.Members.me, {}
  for name in pairs(HSQ.Members.byName) do
    if name == me or not HSQ.Privacy:Asked(name, "gear") then
      local g = call("Gear", "Get", name)
      local ilvl = type(g) == "table" and num(g.ilvl)
      if ilvl then out[name] = ilvl end
    end
  end
  sums.ilvl = out
  return out
end

-- A team's attendance over its last 10 raids: { all = name -> record, pcts = name -> share }.
local function attendance(team)
  sums.att = sums.att or {}
  local a = sums.att[team]
  if a == nil then
    a = false
    local all = call("Raids", "Attendance", team, 10)
    if type(all) == "table" then
      local pcts = {}
      for n, x in pairs(all) do
        if type(x) == "table" and type(x.pct) == "number" then pcts[n] = x.pct end
      end
      a = { all = all, pcts = pcts }
    end
    sums.att[team] = a
  end
  return a or nil
end

-- Today's plans by everyone (a new day empties them, so they are also re-read now and then).
local function plans()
  local now = clock()
  if not sums.plans or now - (sums.plansAt or 0) > PLANS_TTL or now < (sums.plansAt or 0) then
    local p = call("Finder", "Plans")
    sums.plans, sums.plansAt = type(p) == "table" and p or {}, now
  end
  return sums.plans
end

-- Is this item on one of my lists (the Wishlist or one I made)? Asked once per item.
local function onMyLists(id)
  local known = sums.lists
  if not known then known = {}; sums.lists = known end
  local v = known[id]
  if v == nil then
    local has = call("Lists", "Has", id)
    v = type(has) == "table" and #has > 0
    known[id] = v
  end
  return v
end

-- How many of the upgrades a guildmate could craft for me each crafter can make.
-- (The list of upgrades names one crafter per item; here everybody who knows
-- the recipe is counted.)
local function upgradeCounts()
  local now = clock()
  if upgrades.by and now - upgrades.at <= UPGRADES_TTL and now >= upgrades.at then return upgrades.by end
  local by, wanted = {}, nil
  local list = call("Professions", "UpgradesForMe")
  for _, u in ipairs(type(list) == "table" and list or {}) do
    if type(u) == "table" and u.item ~= nil then
      wanted = wanted or {}
      wanted[u.item] = true
    end
  end
  if wanted then
    local people = call("Professions", "People")
    for crafter, person in pairs(type(people) == "table" and people or {}) do
      local profs = type(person) == "table" and type(person.profs) == "table" and person.profs or {}
      local seen, n = {}, 0
      for _, p in pairs(profs) do
        for _, item in pairs(type(p) == "table" and type(p.o) == "table" and p.o or {}) do
          if wanted[item] and not seen[item] then seen[item] = true; n = n + 1 end
        end
      end
      if n > 0 then by[crafter] = n end
    end
  end
  upgrades.by, upgrades.at = by, now
  return by
end

local function forget()
  if factCount > 0 then facts, factCount = {}, 0 end
  if HoverCard.shown then HoverCard.stale = true end
end

local function forgetAll()
  forget()
  if next(sums) ~= nil then sums = {} end
end

-- The guild's records announce a change a moment after it happens; their
-- version number moves at once. Nothing kept from before it moved is used.
local seenVersion
local function upToDate()
  local version = HSQ.Ledger and HSQ.Ledger.version
  if version ~= seenVersion then
    seenVersion = version
    forgetAll()
  end
end

HSQ:On("LEDGER_CHANGED", forgetAll)
HSQ:On("LISTS_CHANGED", forgetAll)
HSQ:On("PRIVACY_CHANGED", forgetAll)
HSQ:On("LEGENDS_UPDATED", forget)
HSQ:On("PAGE_UPDATED", forget)
HSQ:On("PEOPLE_CHANGED", forget) -- (the People I've Met book: its line and my note)
HSQ:On("QUESTS_UPDATED", forget) -- (their group and the quests we share)
HSQ:On("PREPARED_CHANGED", forget) -- (their prepared streak)
HSQ:On("GEAR_UPDATED", function(name)
  forget()
  sums.ilvl = nil
  if name == HSQ.Members.me then upgrades.by = nil end
end)
HSQ:On("PROFESSIONS_UPDATED", function()
  forget()
  upgrades.by = nil
end)
HSQ:On("ROSTER_UPDATED", function(first, diff)
  forget()
  -- places only move when somebody joined or left (gear has its own event)
  if first or type(diff) ~= "table" or #(diff.joined or {}) > 0 or #(diff.left or {}) > 0 then sums.ilvl = nil end
end)
HSQ:On("SETTING_CHANGED", function(key)
  if key == "hoverCards" or key == "*" then
    if not HoverCard.Enabled() then HoverCard:Hide() end
  end
  if key ~= "hoverCards" then forgetAll() end -- sharing switches, the look, downloading pages
end)

---------------------------------------------------------------------------
-- The facts: everything the card would say about `name`
---------------------------------------------------------------------------
-- Returns a table (a new one is worked out at most every few seconds per name):
--   name, isMe, member (in the guild roster), class, title (name in class color),
--   who ("Level 50 Druid (Feral), Recruit"), alts ("Alt of X" / "Alts: A, B"),
--   online, zone, usesAddon, status (the whole status line), statusNotice,
--   numbers = { { key, label, value, place } x 4 }, showNumbers, numbersNotice,
--   titles = { names }, titlesMore, titlesNotice,
--   togetherTitle, together = { { text, notice } },
--   professions = { bars = { { name, skill, max } }, rest }, professionsNotice,
--   note, banner = { path, l, r, t, b, natural }, bannerNotice, hint,
--   notices = every privacy line on the card, in order (never more than two)
local function build(name)
  local Members, Privacy = HSQ.Members, HSQ.Privacy
  local isMe = name == Members.me
  local m = Members:Get(name)
  local f = { name = name, isMe = isMe, member = m ~= nil, numbers = {}, titles = {}, titlesMore = 0,
    together = {}, notices = {} }

  -- my own card ignores what I keep private: it is my own data on my own screen
  local function private(category)
    return not isMe and Privacy:Asked(name, category) == true
  end
  -- the muted line that stands where a private block would be: one per
  -- category, two on the whole card, then no more are added
  local noticed = {}
  local function notice(category)
    if noticed[category] or #f.notices >= MAX_NOTICES then return nil end
    noticed[category] = true
    local text = Privacy:Notice(name, category)
    f.notices[#f.notices + 1] = text
    return text
  end

  -- who they are
  local gear = not private("gear") and call("Gear", "Get", name) or nil
  if type(gear) ~= "table" then gear = nil end
  local class = (m and str(m.class)) or (gear and str(gear.class)) or nil
  f.class = class
  f.title = HSQ.MemberCard.ClassColor(class) .. plain(name) .. "|r"
  local level = (m and num(m.level)) or (gear and num(gear.level))
  local who = {}
  if level then who[#who + 1] = L["Level"] .. " " .. level end
  local classLabel = class and HSQ.Census.CLASS_LABEL[class]
  if classLabel then who[#who + 1] = L[classLabel] end
  local line = table.concat(who, " ")
  local profile = call("Census", "Profile", name)
  local spec = (gear and str(gear.spec)) or (type(profile) == "table" and str(profile.spec)) or nil
  if spec and line ~= "" then line = line .. " (" .. plain(spec) .. ")" end
  local rank = m and str(m.rankName)
  if rank then line = line ~= "" and (line .. ", " .. rank) or rank end
  f.who = line ~= "" and line or nil
  -- the mark beside their name and the line under it, when the guild's
  -- records say they are theirs (they come with the page: private with it)
  local Flair = HSQ.Pages and HSQ.Pages.Flair
  if type(Flair) == "function" and not private("page") then
    local ok, flair = pcall(Flair, name)
    if ok and type(flair) == "table" then
      if str(flair.mark) then
        f.mark = flair.mark
        local icon = "|T" .. flair.mark .. ":16:16:0:0:64:64:5:59:5:59|t "
        f.title = icon .. f.title
      end
      if str(flair.line) then
        f.flairLine = flair.line
        f.who = GOLD .. plain(flair.line) .. "|r" .. (f.who and ("\n" .. f.who) or "")
      end
    end
  end

  local main = call("Alts", "MainOf", name) or name
  if main ~= name then
    f.alts = string.format(L["Alt of %s"], main)
  else
    local alts = call("Alts", "AltsOf", name)
    if type(alts) == "table" and #alts > 0 then
      local shown = table.concat(alts, ", ", 1, math.min(#alts, ALTS_SHOWN))
      if #alts > ALTS_SHOWN then shown = string.format(L["%s and %d more"], shown, #alts - ALTS_SHOWN) end
      f.alts = string.format(L["Alts: %s"], shown)
    end
  end

  -- whether they're around (where they are and when they were last seen: private on request)
  local status = {}
  if m then
    if private("activity") then
      f.statusNotice = notice("activity")
    elseif m.online then
      f.online = true
      local zone = str(m.zone)
      if zone and private("location") then
        zone = nil
        f.statusNotice = notice("location")
      end
      f.zone = zone
      status[#status + 1] = GREEN .. L["Online"] .. "|r" .. (zone and (DOT .. zone) or "")
    else
      local seen = num(m.lastSeen)
      if not seen then
        status[#status + 1] = L["Offline"]
      else
        local days = math.floor((Util.Now() - seen) / DAY)
        status[#status + 1] = days <= 0 and L["Offline, seen today"]
          or Util.Plural(days, L["Offline, seen yesterday"], L["Offline, seen %d days ago"])
      end
    end
  end
  if call("Census", "UsesAddon", name) then
    f.usesAddon = true
    status[#status + 1] = L["Uses Hearthsquare"]
  end
  f.status = #status > 0 and table.concat(status, DOT) or nil

  -- four numbers: item level, raid attendance, Warmarks, time in the guild
  local n1 = { key = "ilvl", label = L["Item level"], value = "-" }
  local n2 = { key = "attendance", label = L["Attendance"], value = "-" }
  local n3 = { key = "warmarks", label = L["Warmarks"], value = "-" }
  local n4 = { key = "member", label = L["In the guild"], value = "-" }
  f.numbers = { n1, n2, n3, n4 }
  if private("gear") then
    f.numbersNotice = notice("gear")
  else
    local ilvl = gear and num(gear.ilvl)
    if ilvl then
      n1.value = tostring(math.floor(ilvl + 0.5))
      n1.place = placeText(placeIn(ilvlBoard(), name))
    end
  end
  if HSQ.DB:GuildKey() then
    local teams = call("Teams", "ForPlayer", main)
    local team = type(teams) == "table" and teams[1] or nil
    if not team and isMe then team = call("Teams", "Default") end
    if type(team) == "string" then
      local att = attendance(team)
      local mine = att and att.all[main]
      if type(mine) == "table" and type(mine.pct) == "number" then
        n2.value = math.floor(mine.pct * 100 + 0.5) .. "%"
        n2.place = placeText(placeIn(att.pcts, main))
      end
      local standings = call("Warmarks", "Standings", team)
      local st = type(standings) == "table" and standings[main]
      if type(st) == "table" then
        n3.value = tostring(st.bal or 0)
        n3.place = placeText(call("Warmarks", "Place", team, main))
      end
    end
  end
  local since = num(call("History", "MemberSince", name))
  if since then
    n4.value = span(Util.Now() - since)
    n4.place = date("%d %b %Y", since)
  end
  f.showNumbers = m ~= nil
  for _, n in ipairs(f.numbers) do
    if n.value ~= "-" then f.showNumbers = true end
  end

  -- titles from the Hall of Legends
  if private("stats") then
    f.titlesNotice = notice("stats")
  else
    local held = call("Legends", "TitlesOf", name, "all")
    for _, t in ipairs(type(held) == "table" and held or {}) do
      local title = type(t) == "table" and type(t.def) == "table" and t.def.title
      if type(title) == "string" then
        if #f.titles < TITLES_SHOWN then f.titles[#f.titles + 1] = L[title] else f.titlesMore = f.titlesMore + 1 end
      end
    end
  end

  -- you and them: only for other people, only lines that are true
  if not isMe then
    local lines = f.together
    if private("wishlists") then
      local text = notice("wishlists")
      if text then lines[#lines + 1] = { text = text, notice = true } end
    else
      local shared = 0
      local wish = call("Finder", "Wishlist", name)
      for _, w in ipairs(type(wish) == "table" and wish or {}) do
        if type(w) == "table" and type(w.id) == "number" and onMyLists(w.id) then shared = shared + 1 end
      end
      if shared > 0 then
        lines[#lines + 1] = { text = Util.Plural(shared, L["Wants 1 item that is on your lists"], L["Wants %d items that are on your lists"]) }
      end
    end
    if private("plans") then
      local text = notice("plans")
      if text then lines[#lines + 1] = { text = text, notice = true } end
    else
      local plan = plans()[name]
      local acts = type(plan) == "table" and type(plan.acts) == "table" and plan.acts or nil
      local first = acts and acts[1]
      if type(first) == "table" then
        local label = HSQ.Finder and HSQ.Finder.ACTIVITY_LABEL and HSQ.Finder.ACTIVITY_LABEL[first.kind]
        local what = str(first.what) and plain(first.what) or (label and L[label]) or nil
        if what then
          local text = planLine(what, plan.role)
          if #acts > 1 then text = text .. " " .. string.format(L["(+%d more)"], #acts - 1) end
          lines[#lines + 1] = { text = text }
        end
      end
    end
    -- who they are out with, and the dungeon quests we both still have to
    -- do. (The Quests module leaves out anybody who keeps these private.)
    local group = call("Quests", "GroupOf", name)
    local size = type(group) == "table" and num(group.size) or nil
    if size and size > 1 then
      local here = str(group.here)
      lines[#lines + 1] = { text = here and string.format(L["In a group of %d in %s"], size, plain(here))
        or string.format(L["In a group of %d"], size) }
    end
    local people = call("Quests", "People")
    local theirs = type(people) == "table" and type(people[name]) == "table" and people[name].q or nil
    if type(theirs) == "table" then
      local mine, both = {}, 0
      local own = call("Quests", "Mine")
      for _, q in ipairs(type(own) == "table" and own or {}) do
        if type(q) == "table" and q.id and not q.complete then mine[q.id] = true end
      end
      for _, q in ipairs(theirs) do
        if type(q) == "table" and q.id and mine[q.id] and not q.complete then both = both + 1 end
      end
      if both > 0 then
        lines[#lines + 1] = { text = Util.Plural(both, L["Shares 1 dungeon quest with you"], L["Shares %d dungeon quests with you"]) }
      end
    end
    -- (a crafter who keeps their professions private is never counted; the
    -- professions block below says so)
    if not private("professions") and call("Professions", "Listed", name) ~= false then
      local count = upgradeCounts()[name] or 0
      if count > 0 then
        lines[#lines + 1] = { text = Util.Plural(count, L["Can craft 1 upgrade for you"], L["Can craft %d upgrades for you"]) }
      end
    end
    -- a run of raid nights they came fully supplied to (everyone may see streaks)
    local streak = num(call("Prepared", "Streak", name))
    if streak and streak >= 2 then
      lines[#lines + 1] = { text = string.format(L["Prepared for %d raids in a row"], streak) }
    end
    local black = str(call("People", "BlackLine", name)) -- (on my blacklist, with my reason)
    if black then lines[#lines + 1] = { text = black } end
    local met = str(call("People", "Summary", name))
    -- (never played with them: the book's line would only say the same again)
    if met and not (black and met == str(call("People", "BlackSince", name))) then lines[#lines + 1] = { text = met } end
    if #lines > 0 then f.togetherTitle = string.format(L["You and %s"], plain(name)) end
  end

  -- professions: the two best as bars, the rest in one line
  if private("professions") then
    f.professionsNotice = notice("professions")
  else
    local list = call("Census", "ProfessionsOf", name)
    if type(list) == "table" and #list > 0 then
      local sorted = {}
      for _, p in ipairs(list) do
        if type(p) == "table" and str(p.name) then sorted[#sorted + 1] = { name = p.name, skill = num(p.skill) } end
      end
      table.sort(sorted, function(a, b)
        if (a.skill or -1) ~= (b.skill or -1) then return (a.skill or -1) > (b.skill or -1) end
        return a.name < b.name
      end)
      local bars, rest = {}, {}
      for _, p in ipairs(sorted) do
        if p.skill and p.skill > 0 and #bars < BARS_SHOWN then
          local max = num(call("Professions", "MaxSkill", name, p.name, p.skill)) or 300
          bars[#bars + 1] = { name = plain(p.name), skill = p.skill, max = math.max(max, p.skill) }
        else
          rest[#rest + 1] = plain(p.name) .. (p.skill and (" " .. p.skill) or "")
        end
      end
      if #sorted > 0 then f.professions = { bars = bars, rest = #rest > 0 and table.concat(rest, ", ") or nil } end
    end
  end

  -- my own note about them
  if not isMe then f.note = str(call("People", "Note", name)) end

  -- the painting of their page, in the Hearthsquare look, when a copy is kept
  -- here. (Worked out last: of all the privacy lines this one matters least,
  -- so it is the first to give way when the card already has two.)
  local Pages = HSQ.Pages
  if Pages and Pages.SceneTexture and HSQ.Skin and HSQ.Skin:Enabled() then
    if private("page") then
      f.bannerNotice = notice("page")
    else
      local page
      if isMe then page = call("Pages", "Mine")
      elseif Settings:Get("downloadPages") ~= false then
        -- (the stored copy, without counting a hover as a visit to the page)
        if Pages.CachedCopy then page = call("Pages", "CachedCopy", name) else page = call("Pages", "Cached", name) end
      end
      if type(page) == "table" then
        local keys = { str(page.scene) }
        local ok, fallback = pcall(Pages.DefaultScene)
        if ok and type(fallback) == "string" then keys[#keys + 1] = fallback end
        for _, key in ipairs(keys) do
          local okT, path, l, r, t, b = pcall(Pages.SceneTexture, key)
          if okT and path then
            -- a town plate is 3:2, a dungeon or raid plate 2:1
            f.banner = { path = path, l = l or 0, r = r or 1, t = t or 0, b = b or 1, natural = key:sub(1, 5) == "town:" and 1.5 or 2 }
            break
          end
        end
      end
    end
  end

  f.hint = L["Click: page. Right-click: menu. Shift-click: whisper."]
  return f
end

function HoverCard.Facts(name)
  if not str(name) then return nil end
  upToDate()
  local now = clock()
  local hit = facts[name]
  if hit and now >= hit.at and now - hit.at < FACTS_TTL then return hit.facts end
  if factCount >= FACTS_MAX then facts, factCount = {}, 0 end
  local made = build(name)
  if not facts[name] then factCount = factCount + 1 end
  facts[name] = { at = now, facts = made }
  return made
end

function HoverCard.Enabled()
  return Settings:Get("hoverCards") ~= false
end

---------------------------------------------------------------------------
-- The frame (made once)
---------------------------------------------------------------------------
-- The part of a painting that fills a w x h strip without stretching it: the
-- full width with top and bottom trimmed evenly, or the full height with the
-- sides trimmed. art = { l, r, t, b, natural (its width / height) }.
function HoverCard.Crop(art, w, h)
  local l, r, t, b = art.l or 0, art.r or 1, art.t or 0, art.b or 1
  local shape = art.natural or 1.5
  local aspect = (w and h and h > 0) and (w / h) or shape
  if aspect >= shape then
    local keep = (b - t) * shape / aspect
    local v = t + ((b - t) - keep) / 2
    return l, r, v, v + keep
  end
  local keep = (r - l) * aspect / shape
  local u = l + ((r - l) - keep) / 2
  return u, u + keep, t, b
end

local function height(fs, fallback)
  local h = fs:GetStringHeight()
  if type(h) ~= "number" or h <= 0 then return fallback or 12 end
  return h
end

local function width(fs, fallback)
  local measure = fs.GetUnboundedStringWidth or fs.GetStringWidth
  local w = measure and measure(fs)
  if type(w) ~= "number" or w <= 0 then return fallback or 60 end
  return w
end

function HoverCard:Build()
  local skinned = HSQ.Skin and HSQ.Skin:Enabled()
  local f = CreateFrame("Frame", nil, UIParent, not skinned and "BackdropTemplate" or nil)
  f:SetSize(WIDTH, 120)
  f:SetFrameStrata("TOOLTIP")
  f:SetClampedToScreen(true)
  f:EnableMouse(false) -- it never takes the mouse away from the row under it
  W.DialogBackdrop(f, 20)

  -- the painting of their page: a thin strip inside the frame's rim
  f.bannerEdge = f:CreateTexture(nil, "ARTWORK", nil, 0)
  f.bannerEdge:SetPoint("TOPLEFT", INSET, -INSET)
  f.bannerEdge:SetPoint("TOPRIGHT", -INSET, -INSET)
  f.bannerEdge:SetHeight(BANNER_H)
  f.bannerEdge:SetColorTexture(HSQ.Skin:Role("edge"))
  f.banner = f:CreateTexture(nil, "ARTWORK", nil, 1)
  f.banner:SetPoint("TOPLEFT", f.bannerEdge, "TOPLEFT", 1, -1)
  f.banner:SetPoint("BOTTOMRIGHT", f.bannerEdge, "BOTTOMRIGHT", -1, 1)
  f.bannerShade = f:CreateTexture(nil, "ARTWORK", nil, 2)
  f.bannerShade:SetPoint("BOTTOMLEFT", f.banner, "BOTTOMLEFT")
  f.bannerShade:SetPoint("BOTTOMRIGHT", f.banner, "BOTTOMRIGHT")
  f.bannerShade:SetHeight(22)
  f.bannerShade:SetColorTexture(1, 1, 1, 1)
  if f.bannerShade.SetGradient and CreateColor then
    pcall(f.bannerShade.SetGradient, f.bannerShade, "VERTICAL", CreateColor(HSQ.Skin:Role("shade", 0.55)), CreateColor(0, 0, 0, 0))
  else
    f.bannerShade:SetColorTexture(HSQ.Skin:Role("shade", 0.2))
  end

  -- who they are
  f.icon = f:CreateTexture(nil, "ARTWORK", nil, 3)
  f.icon:SetSize(ICON, ICON)
  f.name = W.Text(f, "", "GameFontNormalLarge")
  f.name:SetWidth(CONTENT - ICON - 10)
  f.name:SetWordWrap(false)
  f.who = W.Text(f, "", "GameFontHighlightSmall")
  f.who:SetWidth(CONTENT - ICON - 10)
  f.who:SetWordWrap(true)
  f.alts = W.Text(f, "", "GameFontDisableSmall")
  f.alts:SetWidth(CONTENT - ICON - 10)
  f.alts:SetWordWrap(true)

  -- four small numbers in a row: the number, what it is, and the place
  f.tiles = {}
  local tw = math.floor((CONTENT - TILE_GAP * 3) / 4)
  f.tileWidth = tw
  for i = 1, 4 do
    local t = CreateFrame("Frame", nil, f)
    t:SetSize(tw, TILE_H)
    local bg = t:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(HSQ.Skin:Role("shade", 0.32))
    local top = t:CreateTexture(nil, "BORDER")
    top:SetPoint("TOPLEFT"); top:SetPoint("TOPRIGHT")
    top:SetHeight(1)
    top:SetColorTexture(HSQ.Skin:Role("trimLine", 0.45))
    Util.Crisp(top)
    t.value = W.Text(t, "", "GameFontNormal", "CENTER")
    t.value:SetPoint("TOP", 0, -6)
    t.label = W.Text(t, "", "GameFontDisableSmall", "CENTER")
    t.label:SetPoint("TOP", t.value, "BOTTOM", 0, -2)
    t.place = W.Text(t, "", "GameFontHighlightSmall", "CENTER")
    t.place:SetPoint("BOTTOM", 0, 5)
    for _, fs in ipairs({ t.value, t.label, t.place }) do
      fs:SetWidth(tw - 4)
      fs:SetWordWrap(false)
    end
    f.tiles[i] = t
  end

  -- titles: small tags, then "and N more"
  f.tags = {}
  for i = 1, TITLES_SHOWN do
    local tag = CreateFrame("Frame", nil, f)
    tag:SetHeight(TAG_H)
    local bg = tag:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    bg:SetColorTexture(HSQ.Skin:Role("rowChosen"))
    local edge = tag:CreateTexture(nil, "BORDER")
    edge:SetPoint("BOTTOMLEFT"); edge:SetPoint("BOTTOMRIGHT")
    edge:SetHeight(1)
    edge:SetColorTexture(HSQ.Skin:Role("trimLine", 0.6))
    Util.Crisp(edge)
    tag.text = W.Text(tag, "", "GameFontHighlightSmall", "CENTER")
    tag.text:SetPoint("CENTER", 0, 0)
    tag.text:SetWordWrap(false)
    f.tags[i] = tag
  end
  f.tagMore = W.Text(f, "", "GameFontDisableSmall")
  f.tagMore:SetWordWrap(false)

  -- professions: a name and a skill bar each
  f.profRows = {}
  for i = 1, BARS_SHOWN do
    local r = CreateFrame("Frame", nil, f)
    r:SetSize(CONTENT, ROW_H)
    r.name = W.Text(r, "", "GameFontHighlightSmall")
    r.name:SetPoint("LEFT", 0, 0)
    r.name:SetWidth(108)
    r.name:SetWordWrap(false)
    r.back = r:CreateTexture(nil, "BACKGROUND")
    r.back:SetColorTexture(HSQ.Skin:Role("shade"))
    r.meter = W.Meter(r, CONTENT - 114, 14)
    r.meter:SetPoint("LEFT", 114, 0)
    r.back:SetAllPoints(r.meter)
    f.profRows[i] = r
  end

  -- everything else is lines of text and thin rules, taken from here as needed
  f.lines, f.used = {}, {}
  f.rules, f.rulesUsed = {}, 0

  -- While it is up, the card keeps an eye on the row it belongs to: a row that
  -- went away takes the card with it, a list scrolled under the mouse changes
  -- whose card it is, and fresh data is drawn.
  f:SetScript("OnUpdate", function(self, elapsed)
    self.since = (self.since or 0) + (type(elapsed) == "number" and elapsed or 0)
    if self.since < WATCH then return end
    self.since = 0
    HoverCard:Watch()
  end)
  f:Hide()
  self.frame = f
end

-- The next free line of text in a font (made the first time it is needed).
function HoverCard:Line(font)
  local f = self.frame
  local list = f.lines[font]
  if not list then list = {}; f.lines[font] = list end
  local n = (f.used[font] or 0) + 1
  f.used[font] = n
  local fs = list[n]
  if not fs then
    fs = W.Text(f, "", font)
    fs:SetWidth(CONTENT)
    fs:SetWordWrap(true)
    fs:SetJustifyV("TOP")
    fs:SetSpacing(2)
    list[n] = fs
  end
  fs:Show()
  return fs
end

function HoverCard:Rule()
  local f = self.frame
  local n = f.rulesUsed + 1
  f.rulesUsed = n
  local tex = f.rules[n]
  if not tex then
    tex = Util.Crisp(f:CreateTexture(nil, "ARTWORK"))
    tex:SetSize(CONTENT, 1)
    tex:SetColorTexture(HSQ.Skin:Role("trimLine", 0.35))
    f.rules[n] = tex
  end
  tex:Show()
  return tex
end

---------------------------------------------------------------------------
-- Drawing the facts
---------------------------------------------------------------------------
function HoverCard:Fill(d)
  local f = self.frame
  for font in pairs(f.used) do f.used[font] = 0 end
  f.rulesUsed = 0
  local y = PAD -- how far down the next thing goes

  local function text(font, words, gap, maxLines)
    local fs = self:Line(font)
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(y + (gap or 0)))
    if fs.SetMaxLines then fs:SetMaxLines(maxLines or 0) end
    fs:SetText(words)
    y = y + (gap or 0) + height(fs, 12)
    return fs
  end
  local function rule()
    local tex = self:Rule()
    tex:ClearAllPoints()
    tex:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(y + 7))
    y = y + 14
  end

  -- the painting, cropped to the strip (never stretched)
  local art = d.banner
  f.banner:SetShown(art ~= nil)
  f.bannerEdge:SetShown(art ~= nil)
  f.bannerShade:SetShown(art ~= nil)
  if art then
    f.banner:SetTexture(art.path)
    f.banner:SetTexCoord(HoverCard.Crop(art, WIDTH - 2 * INSET - 2, BANNER_H - 2))
    y = INSET + BANNER_H + 10
  end
  if d.bannerNotice then text("GameFontDisableSmall", d.bannerNotice); y = y + 6 end

  -- who they are
  HSQ.MemberCard.ClassIcon(f.icon, d.class)
  f.icon:ClearAllPoints()
  f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
  local tx, ty = PAD + ICON + 10, y
  f.name:ClearAllPoints()
  f.name:SetPoint("TOPLEFT", f, "TOPLEFT", tx, -ty)
  f.name:SetText(d.title or d.name)
  W.FitText(f.name, CONTENT - ICON - 10, 11)
  ty = ty + height(f.name, 16) + 2
  for _, part in ipairs({ { f.who, d.who }, { f.alts, d.alts } }) do
    local fs, words = part[1], part[2]
    fs:SetShown(words ~= nil)
    if words then
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", f, "TOPLEFT", tx, -ty)
      fs:SetText(words)
      ty = ty + height(fs, 12) + 2
    end
  end
  y = math.max(y + ICON, ty) + 8

  -- whether they're around
  if d.status then text("GameFontHighlightSmall", d.status) end
  if d.statusNotice then text("GameFontDisableSmall", d.statusNotice, d.status and 2 or 0) end
  if d.status or d.statusNotice then y = y + 8 end

  -- the four numbers
  for i, t in ipairs(f.tiles) do
    local n = d.showNumbers and d.numbers[i]
    t:SetShown(n and true or false)
    if n then
      t:ClearAllPoints()
      t:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + (i - 1) * (f.tileWidth + TILE_GAP), -y)
      t.value:SetText(n.value)
      t.label:SetText(n.label)
      t.place:SetText(n.place or "")
      W.FitText(t.value, f.tileWidth - 4, 9)
      W.FitText(t.label, f.tileWidth - 4, 8)
      W.FitText(t.place, f.tileWidth - 4, 8)
    end
  end
  if d.showNumbers then y = y + TILE_H + 8 end
  if d.numbersNotice then text("GameFontDisableSmall", d.numbersNotice); y = y + 8 end

  -- titles
  local x = 0
  for i, tag in ipairs(f.tags) do
    local title = d.titles[i]
    tag:SetShown(title ~= nil)
    if title then
      tag.text:SetText(title)
      local w = math.min(CONTENT, math.floor(width(tag.text, 80) + 14))
      if x > 0 and x + w > CONTENT then x = 0; y = y + TAG_H + 4 end
      tag:SetWidth(w)
      tag:ClearAllPoints()
      tag:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + x, -y)
      x = x + w + 6
    end
  end
  local more = #d.titles > 0 and (d.titlesMore or 0) > 0
  f.tagMore:SetShown(more)
  if more then
    f.tagMore:SetText(string.format(L["and %d more"], d.titlesMore))
    if x + width(f.tagMore, 70) > CONTENT then x = 0; y = y + TAG_H + 4 end
    f.tagMore:ClearAllPoints()
    f.tagMore:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + x + 2, -(y + 4))
  end
  if #d.titles > 0 then y = y + TAG_H + 8 end
  if d.titlesNotice then text("GameFontDisableSmall", d.titlesNotice); y = y + 8 end

  -- you and them
  if d.togetherTitle then
    y = y - 6
    rule()
    text("GameFontNormalSmall", d.togetherTitle)
    for _, l in ipairs(d.together) do
      text(l.notice and "GameFontDisableSmall" or "GameFontHighlightSmall", l.text, 3, 3)
    end
    y = y + 8
  end

  -- professions
  local profs = d.professions
  if profs or d.professionsNotice then
    y = y - 6
    rule()
    if profs then text("GameFontNormalSmall", L["Professions"]); y = y + 3 end
  end
  for i, r in ipairs(f.profRows) do
    local bar = profs and profs.bars[i]
    r:SetShown(bar and true or false)
    if bar then
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -y)
      r.name:SetText(bar.name)
      r.meter:Set(bar.skill / bar.max, bar.skill .. " / " .. bar.max, bar.skill >= bar.max)
      y = y + ROW_H + 2
    end
  end
  if profs and profs.rest then text("GameFontHighlightSmall", profs.rest, 2, 2) end
  if d.professionsNotice then text("GameFontDisableSmall", d.professionsNotice) end
  if profs or d.professionsNotice then y = y + 8 end

  -- my note about them
  if d.note then
    y = y - 6
    rule()
    text("GameFontNormalSmall", L["My note"])
    text("GameFontHighlightSmall", plain(d.note), 3, 4)
    y = y + 8
  end

  -- what a click does
  y = y - 6
  rule()
  text("GameFontDisableSmall", d.hint)

  for font, list in pairs(f.lines) do
    for i = (f.used[font] or 0) + 1, #list do list[i]:Hide() end
  end
  for i = f.rulesUsed + 1, #f.rules do f.rules[i]:Hide() end
  f:SetHeight(math.floor(y + PAD - 2))
end

-- Beside the row: to its right, to its left when there is no room there.
-- (The game keeps the card on the screen whichever side it is on.)
function HoverCard.Side(anchor, card)
  local right = anchor.GetRight and anchor:GetRight()
  local scale = anchor.GetEffectiveScale and anchor:GetEffectiveScale()
  local screen, uiScale = UIParent:GetWidth(), UIParent:GetEffectiveScale()
  local mine = card and card.GetEffectiveScale and card:GetEffectiveScale() or uiScale
  if type(right) ~= "number" or type(scale) ~= "number" or type(screen) ~= "number" or type(uiScale) ~= "number"
    or type(mine) ~= "number" then
    return "RIGHT"
  end
  -- all in real screen pixels: the row and the card may be scaled differently
  local room = screen * uiScale - right * scale
  return room < (WIDTH + SIDE_GAP) * mine and "LEFT" or "RIGHT"
end

function HoverCard:Render(anchor, name)
  local d = HoverCard.Facts(name)
  if not d or not anchor then return self:Hide() end
  if not self.frame then self:Build() end
  local f = self.frame
  self:Fill(d)
  local side = HoverCard.Side(anchor, f)
  f:ClearAllPoints()
  if side == "LEFT" then
    f:SetPoint("TOPRIGHT", anchor, "TOPLEFT", -SIDE_GAP, 0)
  else
    f:SetPoint("TOPLEFT", anchor, "TOPRIGHT", SIDE_GAP, 0)
  end
  -- a list row carries its member: the card follows the row when the list scrolls
  local row = rawget(anchor, "data")
  self.follow = type(row) == "table" and row.member == name
  self.anchor, self.shown, self.facts, self.side, self.stale = anchor, name, d, side, nil
  f.since = 0
  f:Show()
end

function HoverCard:Watch()
  local anchor = self.anchor
  if not anchor or not self.shown then return end
  if anchor.IsVisible and anchor:IsVisible() == false then return self:Hide() end
  if self.follow then
    local row = rawget(anchor, "data")
    local member = type(row) == "table" and str(row.member) or nil
    if not member then return self:Hide() end
    if member ~= self.shown then return self:Render(anchor, member) end
  end
  if self.stale then self:Render(anchor, self.shown) end
end

---------------------------------------------------------------------------
-- Showing and hiding
---------------------------------------------------------------------------
local pending = { on = false, due = 0 }

local function appear()
  if not pending.on then return end
  if clock() + 0.01 < pending.due then return end -- a later Show is waiting its own turn
  local anchor, name = pending.anchor, pending.name
  pending.on, pending.anchor, pending.name = false, nil, nil
  if HoverCard.Enabled() then HoverCard:Render(anchor, name) end
end

-- Opens the card for `name` beside `anchorFrame`, a moment later. Returns true
-- when a card is on its way, false when there is none to show (hover cards
-- switched off, or no name): the caller then shows its plain tooltip.
function HoverCard:Show(anchorFrame, name)
  if not HoverCard.Enabled() or anchorFrame == nil or not str(name) then return false end
  pending.on, pending.anchor, pending.name, pending.due = true, anchorFrame, name, clock() + DELAY
  C_Timer.After(DELAY, appear)
  return true
end

function HoverCard:Hide()
  pending.on, pending.anchor, pending.name = false, nil, nil
  self.anchor, self.shown, self.facts, self.follow, self.stale = nil, nil, nil, nil, nil
  if self.frame then self.frame:Hide() end
end
