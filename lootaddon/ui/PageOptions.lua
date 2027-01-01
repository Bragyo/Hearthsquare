-- Options: the loot settings of the engine, in a few boxes, and the practice raid.
local _, HSQ = ...
local F, K, L, Settings = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Settings
local Win, RL, Privacy = HSQ.LootWindow, HSQ.RaidLoot, HSQ.Privacy

local BOX = {
  open = { "lootWindowOpen", "raidLootAsk", "lootPopup", "lootMinimap", "lootWindowSize" },
  look = { "lootTooltips", "lootStyle", "blackLoot", "recipeSources", "recipeKnowers", "unclaimedRecipes" },
}
-- (who knows which recipe is only known where professions are shared: with Hearthsquare)
local GUILDS = { recipeKnowers = true, unclaimedRecipes = true }

local function rows(box)
  local out, named = {}, {}
  for _, list in pairs(BOX) do for _, key in ipairs(list) do named[key] = true end end
  local function add(d) if d and not (HSQ.lootOnly and GUILDS[d.key]) then out[#out + 1] = d end end
  if BOX[box] then for _, key in ipairs(BOX[box]) do add(Settings:Def(key)) end
  else for _, d in ipairs(Settings:List("loot")) do if not named[d.key] then add(d) end end end
  return out
end

-- Nothing about me goes out before I said so once (Core/Privacy.lua). The first switch turned
-- on here says it.
local function share(key, on)
  Settings:Set(key, on)
  if not Privacy:Chosen() then if on then Privacy:Confirm() end else Privacy:Publish() end
end

local function list(box, data)
  local l = F.Into(F.List(box, 45, function(r)
    r.name = F.Text(r, 14.5); r.name:SetPoint("LEFT", 13, 0)
    r.on = F.Switch(r, function(v)
      if r.data.share then share(r.data.key, v) else Settings:Set(r.data.key, v) end
      Win:Refresh()
    end); r.on:SetPoint("RIGHT", -13, 0)
    r.pick = F.Pick(r, 150, function()
      local o, d = {}, r.data
      if d.type == "range" then for v = d.min, d.max, d.step or 1 do o[#o + 1] = { value = v, label = tostring(v) } end
      else for _, c in ipairs(d.choices or {}) do o[#o + 1] = { value = c.value, label = L[c.label] } end end
      return o
    end, function(v) Settings:Set(r.data.key, v); Win:Refresh() end); r.pick:SetPoint("RIGHT", -11, 0)
    K.Tip(r)
  end, function(r, d)
    local toggle = d.type == "toggle"
    r.name:SetText(L[d.label]); r.name:SetPoint("RIGHT", toggle and -60 or -170, 0)
    r.on:SetShown(toggle); r.pick:SetShown(not toggle)
    local v = Settings:Get(d.key)
    if d.share then v = Privacy:Chosen() and v end
    if toggle then r.on:Set(v) else r.pick:Set(v) end
    K.Tip(r, L[d.label], L[d.help])
  end), box, nil, 3)
  box.more = F.Text(box, 13, "dim", "RIGHT"); box.more:Hide()
  function box:Fill()
    local all = data()
    l:SetData(all)
    self:SetHead(self.title:GetText(), #all > 3 and string.format(L["%d, scroll for more"], #all) or "")
  end
  return l
end

Win:Page("options", {
  events = { "SETTING_CHANGED", "PRIVACY_CHANGED" },
  build = function(p)
    p.boxes = {}
    local function box(i, title, data)
      local b = F.Box(p, 18 + (i - 1) % 2 * 457, 66 + math.floor((i - 1) / 2) * 182, 447, 172, title)
      b.list = list(b, data)
      p.boxes[i] = b
      return b
    end
    box(1, L["When it opens"], function() return rows("open") end)
    box(2, L["In the raid"], function() return rows("raid") end)
    box(3, L["Tooltips and look"], function() return rows("look") end)
    local b = box(4, L["What others may see"], function()
      local d = Settings:Def("share.wishlists")
      return { { key = d.key, label = d.label, help = d.help, type = "toggle", share = true } }
    end)
    b.note = F.Text(b, 13.5, "dim"); b.note:SetWordWrap(true); b.note:SetPoint("TOPLEFT", 13, -F.HEAD - 56); b.note:SetPoint("RIGHT", -13, 0)
    b.note:SetText(L["What a raid hands out is written into the guild's records, for everybody in it. Your answers to a loot council are seen by the council."])
    local e = F.Box(p, 18, 430, 904, 134, L["Everything else"])
    local function line(i)
      local r = CreateFrame("Frame", nil, e); r:SetPoint("TOPLEFT", 1, -F.HEAD - (i - 1) * 49); r:SetPoint("RIGHT", -1, 0); r:SetHeight(49)
      r.name = F.Text(r, 15); r.name:SetPoint("TOPLEFT", 13, -7)
      r.sub = F.Text(r, 13.5, "dim"); r.sub:SetPoint("BOTTOMLEFT", 13, 7); r.sub:SetPoint("RIGHT", -130, 0)
      if i == 1 then local l = F.Line(r, "thin"); l:SetPoint("BOTTOMLEFT"); l:SetPoint("BOTTOMRIGHT") end
      return r
    end
    local a, h = line(1), line(2)
    a.name:SetText(L["Practice raid"]); a.sub:SetText(L["Try every window alone, with made-up raiders. Nothing is sent and nothing is recorded."])
    a.go = F.Pill(a, L["Start"], function(self) Win:Practice(self) end); a.go:SetPoint("RIGHT", -12, 0)
    h.name:SetText("Hearthsquare")
    h.sub:SetText(HSQ.lootOnly and L["Not installed. Hearthsquare Loot works alone; Hearthsquare adds the rest of the guild: roster, calendar, bank and more."] or L["Installed: its loot pages open here, and both share one set of records."])
    if not HSQ.lootOnly then F.Sign(h, "check", 16, "gold"):SetPoint("RIGHT", -18, 0) end
    p.practice = F.Pill(p, L["Practice raid"], function(self) Win:Practice(self) end, true)
  end,
  refresh = function(p)
    Win:Scene(Win:Painting(Win:Raid(), RL.run and RL.run.zone))
    Win:Head(L["Options"], "Hearthsquare Loot " .. tostring(HSQ.lootVersion or ""), { p.practice })
    for _, b in ipairs(p.boxes) do b:Fill() end
  end,
})
