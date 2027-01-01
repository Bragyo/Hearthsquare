-- The loot log: every raid with what it handed out, to whom and why. The lines are the
-- engine's (Loot/LootLog.lua): what this computer wrote down and what the guild's records say.
local _, HSQ = ...
local F, K, L, Util = HSQ.LootLook, HSQ.BlackKit, HSQ.L, HSQ.Util
local Win, Log, Atlas, Items = HSQ.LootWindow, HSQ.LootLog, HSQ.Atlas, HSQ.Items

local function field(v)
  v = tostring(v == nil and "" or v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H[^|]+|h", ""):gsub("|h", "")
  if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
  return v
end
-- The same columns as Hearthsquare's own export (Guild/Export.lua), so a sheet made for one takes both.
function Win.LogText(list)
  local out = { "Date,Item,ItemID,Winner,Why,Price,Team,Boss,Raid,Handed over" }
  for _, x in ipairs(list or Log:Entries()) do
    local id = type(x.item) == "number" and x.item or Items.IdFromLink(x.link)
    local r, f = { date("%Y-%m-%d %H:%M", x.t), x.link, id, x.to, x.why, x.price or 0, x.team or "", x.boss or "", x.zone or "", x.owed and "no" or "" }, {}
    for i = 1, 10 do f[i] = field(r[i]) end
    out[#out + 1] = table.concat(f, ",")
  end
  return table.concat(out, "\n")
end

local function when(t)
  if date("%Y%m%d", t) == date("%Y%m%d", Util.Now()) then return L["Today"] end
  return date("%d.%m.%Y", t)
end
local function title(g) local inst = g.zone and Atlas:Instance(g.zone); return inst and Atlas:DisplayName(inst) or g.zone or L["Raid"], inst end

Win:Page("log", {
  events = { "LOOT_LOG_CHANGED", "LEDGER_CHANGED", "ATLAS_NAMES" },
  build = function(p)
    p.query = ""
    local b = F.Box(p, 18, 66, 226, 498, L["Raids"]); p.raids = b
    p.nights = F.Into(F.List(b, 74, function(r)
      r.art = r:CreateTexture(nil, "BACKGROUND", nil, 3); r.art:SetPoint("TOPLEFT", 0, 0); r.art:SetPoint("BOTTOMRIGHT", 0, 1)
      r.mark = F.Fill(r, "gold", "ARTWORK", 3); r.mark:SetWidth(4); r.mark:SetPoint("TOPLEFT"); r.mark:SetPoint("BOTTOMLEFT", 0, 1)
      r.name = F.Shade(F.Text(r, 16, "text", "LEFT", true)); r.name:SetPoint("TOPLEFT", 14, -18); r.name:SetPoint("RIGHT", -6, 0)
      r.sub = F.Shade(F.Text(r, 13.5, "dfe8df")); r.sub:SetPoint("TOPLEFT", r.name, "BOTTOMLEFT", 0, -3); r.sub:SetPoint("RIGHT", -6, 0)
      r:SetScript("OnClick", function(self) if self.data then p.key = self.data.key; p.list.offset = 0; Win:Refresh() end end)
    end, function(r, g)
      local on = g.key == p.key
      local name, inst = title(g)
      local path = Win:Painting(inst, g.zone)
      r.art:SetShown(path ~= nil)
      if path then HSQ.Skin:FitPlate(r.art, path, 222, 73); local v = on and 0.75 or 0.4; r.art:SetVertexColor(v, v, v) end -- fixed color: the painting, darker
      r.mark:SetShown(on); r.name:SetText(name)
      local n = Util.Plural(g.n, L["1 item"], L["%d items"])
      r.sub:SetText(when(g.t) .. ", " .. (g.owed > 0 and string.format(L["%s, %d to hand out"], n, g.owed) or n))
    end), b, nil, 2)
    local q = F.Box(p, 256, 66, 666, 498); p.box = q
    p.list = F.Into(F.List(q, 62, function(r)
      r.icon = F.Icon(r, 36); r.icon:SetPoint("LEFT", 12, 0)
      r.name = F.Text(r, 15); r.name:SetPoint("TOPLEFT", 60, -12); r.name:SetWidth(220)
      r.boss = F.Text(r, 13.5, "dim"); r.boss:SetPoint("BOTTOMLEFT", 60, 12); r.boss:SetWidth(220)
      r.who = F.Text(r, 15); r.who:SetPoint("TOPLEFT", 290, -12); r.who:SetPoint("RIGHT", -150, 0)
      r.why = F.Text(r, 13.5, "dim"); r.why:SetPoint("BOTTOMLEFT", 290, 12); r.why:SetPoint("RIGHT", -150, 0)
      r.at = F.Text(r, 13.5, "dim", "RIGHT"); r.at:SetPoint("RIGHT", -13, 0)
      r.done = F.Pill(r, L["Handed over"], function() if r.data then Log:HandedOver(r.data); Win:Refresh() end end); r.done:SetPoint("RIGHT", -11, 0)
      K.Tip(r)
    end, function(r, e)
      local d = r.icon:Put({ id = e.item, link = e.link })
      r.name:SetText(F.Hex(F.Shades(d.quality).name, d.name)); r.boss:SetText(e.boss or L["Boss not known"])
      r.who:SetText(F.Name(e.to, e.class)); r.why:SetText(e.owed and L["Not handed over yet"] or e.why or ""); r.why:Tone(e.owed and "gold" or "dim")
      local mine = e.owed and e.own ~= nil
      r.done:SetShown(mine); r.at:SetShown(not mine); r.at:SetText(date("%H:%M", e.t)); r:SetMine(e.to == HSQ.Members.me)
      K.Tip(r, (e.why or "") ~= "" and e.to or nil, e.why)
    end), q)
    p.none = F.Empty(q, 420)
    p.search = F.Input(p, 180, L["Player or item"], function(t) p.query = t; p.key = nil; p.list.offset, p.nights.offset = 0, 0; p:Later() end, nil, true)
    p.zone = F.Pick(p, nil, function()
      local o, have = { { value = "", label = L["All raids"] } }, {}
      for _, g in ipairs(Log:Nights()) do if g.zone and not have[g.zone] then have[g.zone] = true; o[#o + 1] = { value = g.zone, label = (title(g)) } end end
      return o
    end, function(v) p.only, p.key = v ~= "" and v or nil, nil; Win:Refresh() end)
    p.export = F.Pill(p, L["Export"], function() Win:ShowText(L["Loot log"], Win.LogText()) end)
  end,
  refresh = function(p)
    local nights = {}
    for _, g in ipairs(Log:Nights(p.query)) do if not p.only or g.zone == p.only then nights[#nights + 1] = g end end
    local at
    for _, g in ipairs(nights) do if g.key == p.key then at = g end end
    at = at or nights[1]
    p.key = at and at.key
    p.zone:Set(p.only or "")
    p.nights:SetData(nights)
    local name, inst = L["Loot log"], nil
    if at then name, inst = title(at) end
    Win:Scene(Win:Painting(inst or Win:Raid(), at and at.zone))
    Win:Head(L["Loot log"], L["Everything the raid handed out"], { p.export, p.zone, p.search })
    p.export:SetShown(#Log:Entries() > 0)
    local rows, to, n = {}, {}, 0
    for _, b in ipairs(at and at.bosses or {}) do for _, e in ipairs(b.items) do rows[#rows + 1] = e; if not to[e.to] then to[e.to] = true; n = n + 1 end end end
    table.sort(rows, function(a, b) if a.t ~= b.t then return a.t > b.t end return (a.n or 0) > (b.n or 0) end)
    p.box:SetHead(at and name .. ", " .. when(at.t) or L["Items"], at and Util.Plural(#rows, L["1 item"], L["%d items"]) .. ", " .. Util.Plural(n, L["1 player"], L["%d players"]) or "")
    p.list:SetData(rows)
    p.none:SetShown(#rows == 0)
    p.none:SetText(p.query:find("%S") and L["Nothing found."] or L["No loot yet. Every item from your raids shows up here by itself."])
  end,
})

-- A text to copy out of the game.
function Win:ShowText(head, text)
  local f = self.text
  if not f then
    f = CreateFrame("Frame", nil, self.frame); f:SetSize(620, 400); f:SetPoint("CENTER"); f:SetFrameLevel((self.frame:GetFrameLevel() or 1) + 40); f:EnableMouse(true)
    F.Glow(f, "black", 0.95, 14); F.Shape(f, "disc", 6, "BACKGROUND", 0):Paint("box"); F.Shape(f, "mid", 6, "BORDER", 2):Paint("gold")
    f.title = F.Text(f, 17, "gold", "LEFT", true); f.title:SetPoint("TOPLEFT", 16, -13)
    f.hint = F.Text(f, 13.5, "dim"); f.hint:SetPoint("BOTTOMLEFT", 16, 16); f.hint:SetText(L["Everything is chosen: press Ctrl+C to copy it."])
    f.close = F.Pill(f, L["Close"], function() f:Hide() end); f.close:SetPoint("BOTTOMRIGHT", -14, 11)
    local s = CreateFrame("ScrollFrame", nil, f); s:SetPoint("TOPLEFT", 16, -42); s:SetPoint("BOTTOMRIGHT", -16, 48); s:EnableMouseWheel(true)
    local e = CreateFrame("EditBox", nil, s); e:SetMultiLine(true); e:SetAutoFocus(false); e:SetFont(K.FontFile(), 12, ""); e:SetWidth(588); e:SetMaxLetters(0)
    e:SetTextColor(F.Rgb("text")) -- fixed color: this window's palette
    e:SetScript("OnEscapePressed", function() f:Hide() end)
    s:SetScrollChild(e)
    s:SetScript("OnMouseWheel", function(x, d) x:SetVerticalScroll(math.max(0, math.min(x:GetVerticalScrollRange() or 0, (x:GetVerticalScroll() or 0) - d * 40))) end)
    f.edit = e
    self.text = f
  end
  f.title:SetText(head); f.edit:SetText(text); f:Show()
  f.edit:SetFocus(); f.edit:HighlightText()
end
