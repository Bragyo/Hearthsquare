-- The Loot Atlas: a raid's or dungeon's bosses on the way, and what the chosen one drops as
-- cards. What drops where is the engine's (Loot/Atlas.lua).
local _, HSQ = ...
local F, K, L, Util = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util
local Win, Atlas, Reserves, Items = HSQ.LootWindow, HSQ.Atlas, HSQ.Reserves, HSQ.Items
local FIVE, SMALL = 5, 14
local function me() return HSQ.Members.me end

local function slot(id)
  local f, out = Atlas.Facts(id) or {}, {}
  local loc = f.loc and f.loc ~= "" and _G[f.loc]
  if type(loc) == "string" then out[1] = loc end
  if (f.classID == 2 or f.classID == 4 and (f.subclassID or 0) > 0) and f.loc ~= "INVTYPE_CLOAK" and C_Item and C_Item.GetItemSubClassInfo then
    local ok, name = pcall(C_Item.GetItemSubClassInfo, f.classID, f.subclassID or 0)
    if ok and type(name) == "string" and name ~= loc then out[#out + 1] = name end
  end
  return table.concat(out, ", ")
end

Win:Page("atlas", {
  events = { "ATLAS_NAMES", "RESERVES_CHANGED", "LEDGER_CHANGED", "LISTS_CHANGED", "FINDER_CHANGED" },
  build = function(p)
    p.query, p.from, p.mine = "", 0, true
    local b = CreateFrame("Frame", nil, p); b:SetPoint("TOPLEFT", 18, -208); b:SetSize(904, 356)
    p.area = b
    b:EnableMouseWheel(true)
    b:SetScript("OnMouseWheel", function(_, d) p.from = p.from + (d > 0 and -FIVE or FIVE); Win:Refresh() end)
    p.title = F.Text(b, 19, "gold", "LEFT", true); p.title:SetPoint("TOPLEFT", 0, -4)
    p.right = F.Text(b, 14, "dim", "RIGHT"); p.right:SetPoint("TOPRIGHT", 0, -8)
    p.cards = {}
    for i = 1, FIVE do
      local c = F.Card(b, 172.8, 226, 92, 66); c:SetPoint("TOPLEFT", (i - 1) * 182.8, -32)
      p.cards[i] = c
    end
    local function step(n, tip) return K.IconButton(b, "right", 14, function() p.from = p.from + n; Win:Refresh() end, tip) end
    p.on = step(FIVE, L["More items"]); p.on:SetPoint("BOTTOMRIGHT", 0, 22)
    p.back = step(-FIVE, L["Back"]); p.back.icon:SetRotation(math.pi); p.back:SetPoint("RIGHT", p.on, "LEFT", -2, 0)
    p.page = F.Text(b, 14, "dim", "RIGHT"); p.page:SetPoint("RIGHT", p.back, "LEFT", -8, 0)
    p.notMine = F.Text(b, 13.5, "dim"); p.notMine:SetPoint("BOTTOMLEFT", 0, 66); p.notMine:SetText(L["Not for your class"])
    p.small = {}
    for i = 1, SMALL do local t = F.Icon(b, 32); t:SetPoint("BOTTOMLEFT", (i - 1) * 40, 22); t:SetAlpha(0.65); p.small[i] = t end
    p.none = F.Empty(b, 480)
    p.search = F.Input(p, 170, L["Search all loot"], function(t) p.query = Util.Trim(t); p.from = 0; p:Later() end, nil, true)
    p.place = F.Pick(p, nil, function()
      local o = {}
      for _, kind in ipairs({ "raid", "dungeon" }) do for _, x in ipairs(Atlas:Instances(kind)) do o[#o + 1] = { value = x.name, label = Atlas:DisplayName(x) } end end
      return o
    end, function(v) Win.Saved().place = v; p.at, p.boss, p.from = v, nil, 0; p.search.edit:SetText(""); Win:Refresh() end)
    p.who = F.Pick(p, nil, function() return { { value = true, label = L["For my class"] }, { value = false, label = L["For everybody"] } } end, function(v) p.mine, p.from = v, 0; Win:Refresh() end)
  end,
  refresh = function(p)
    local o = p.opts
    p.opts = nil
    if o then
      if o.place or o.inst then p.at, p.boss, p.from = o.place or o.inst, o.boss, 0 elseif o.boss then p.boss, p.from = o.boss, 0 end
      if o.item then
        local inst, boss = Atlas:SourceOf(o.item)
        if inst then p.at, p.boss, p.from = inst, boss, 0 end
      end
      p.search.edit:SetText(o.text or ""); p.query = o.text or ""
    end
    local inst = p.at and Atlas:Instance(p.at) or Win:Raid()
    local bosses = Win:Bosses(inst, p.boss or "")
    local known = false
    for _, b in ipairs(bosses) do if b.name == p.boss then known = true end end
    -- (what lies beside the bosses stays reachable: the chosen boss may be none of them)
    if not known and p.boss ~= Atlas.OTHER then p.boss = bosses[1] and bosses[1].name or nil; bosses = Win:Bosses(inst, p.boss or "") end
    local searching = #p.query >= 2
    Win:Scene(Win:Painting(inst), bosses, function(b) p.boss, p.from = b.name, 0; p.search.edit:SetText(""); p.query = ""; Win:Refresh() end)
    p.place:Set(inst and inst.name, L["Other places"]); p.who:Set(p.mine); p.who:SetChosen(p.mine)
    Win:Head(inst and Atlas:DisplayName(inst) or L["Loot Atlas"], Util.Plural(#bosses, L["1 boss"], L["%d bosses"]), { p.who, p.place, p.search })

    local my = HSQ.Members:Get(me())
    local class = my and my.class or _G.UnitClass and select(2, _G.UnitClass("player"))
    local all
    if searching then all = Atlas:Search({ text = p.query }, nil, 200) else all = inst and p.boss and Atlas:Items(inst.name, p.boss, { quiet = true }) or {} end
    local good, bad = {}, {}
    for _, x in ipairs(all) do
      local f = Atlas.Facts(x.id) or {}
      if not p.mine or not class or Atlas.CanUse(class, f.classID, f.subclassID, f.loc) then good[#good + 1] = x else bad[#bad + 1] = x end
    end
    local label = p.boss
    for _, b in ipairs(bosses) do if b.name == p.boss then label = b.label end end
    p.title:SetText(searching and string.format(L["Found: %s"], p.query) or p.boss == Atlas.OTHER and L["Other drops"] or label or "")
    p.right:SetText(p.mine and #all > 0 and string.format(L["%d of %d items are for you"], #good, #all) or Util.Plural(#all, L["1 item"], L["%d items"]))
    p.from = math.max(0, math.min(p.from, math.max(0, math.ceil(#good / FIVE) - 1) * FIVE))
    local v = Reserves:View()
    local won = {}
    for _, e in ipairs(HSQ.LootLog:Entries()) do if e.item and not e.along then won[e.item] = won[e.item] or {}; table.insert(won[e.item], e) end end
    for i, c in ipairs(p.cards) do
      local x = good[i + p.from]
      c:SetShown(x ~= nil)
      if x then
        local id = x.id
        local sub = slot(id)
        if x.chance then sub = sub .. (sub ~= "" and ", " or "") .. string.format("%d%%", math.floor(x.chance + 0.5)) end
        if searching and x.boss then sub = x.bossLabel or x.boss end
        local wished = HSQ.Finder:IsWished(id)
        local times = v and v.show and Util.Count(Reserves:Times(id)) or 0
        local state
        if times > 0 then state = Util.Plural(times, L["Reserved by 1"], L["Reserved by %d"])
        elseif won[id] then
          local e = won[id][1]
          for _, w in ipairs(won[id]) do if w.to == me() then e = w end end
          state = e.to == me() and string.format(L["I won it on %s"], date("%d.%m.%Y", e.t)) or string.format(L["%s has it"], F.Name(e.to, e.class))
        elseif wished then state = L["On my Wishlist"] end
        local put = { item = { id = id }, sub = sub, state = state or "" }
        if v and not v.locked then
          local word, on, chosen = Win.ReserveState(v, id)
          put.button, put.usable, put.gold = word, on, chosen
          put.onButton = function() Win.ReservePress(id) end
        else
          put.button = wished and L["Take it off"] or L["Put on my Wishlist"]
          put.onButton = function()
            local link = Items.Link(id) or "item:" .. id
            if wished then Win:Say(HSQ.Finder:RemoveWish(id)) else Win:Say(HSQ.Finder:AddWish(link)) end
            Win:Refresh()
          end
        end
        if searching and x.inst then put.onClick = function() p.at, p.boss, p.from, p.query = x.inst, x.boss, 0, ""; p.search.edit:SetText(""); Win:Refresh() end end
        c:Put(put)
      end
    end
    local pages = #good > FIVE
    p.on:SetShown(pages and p.from + FIVE < #good); p.back:SetShown(pages and p.from > 0); p.page:SetShown(pages)
    p.page:SetText(string.format(L["%d to %d of %d"], p.from + 1, math.min(#good, p.from + FIVE), #good))
    p.notMine:SetShown(#bad > 0)
    for i, t in ipairs(p.small) do local x = bad[i]; t:SetShown(x ~= nil and (i < SMALL - 3 or not pages)); if x then t:Put({ id = x.id }) end end
    p.none:SetShown(#good == 0)
    p.none:SetText(searching and L["Nothing found."] or #all > 0 and L["Nothing here is for your class."] or Items.LootData() and L["Nobody has looted this boss yet. Its loot shows here as soon as it is known."]
      or L["What this boss drops is not known here yet. Its loot shows as soon as you or your guild see it. For complete lists, install the free Hearthsquare Loot Data."])
    p.none:SetWidth(560)
  end,
})
