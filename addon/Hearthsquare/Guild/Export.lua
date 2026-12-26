-- Exports (for Discord, a website or a spreadsheet), loot disputes, absence notes.
local _, HSQ = ...
local Export = HSQ:NewModule("Export")
local Ledger, Util, L = HSQ.Ledger, HSQ.Util, HSQ.L

---------------------------------------------------------------------------
-- Text exports
---------------------------------------------------------------------------
local function csvField(v)
  v = tostring(v == nil and "" or v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H[^|]+|h", ""):gsub("|h", "")
  if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
  return v
end
-- Every row is as wide as the header (empty cells stay in place).
local function csv(rows)
  local out, width = {}, #rows[1]
  for _, r in ipairs(rows) do
    local f = {}
    for i = 1, width do f[i] = csvField(r[i]) end
    out[#out + 1] = table.concat(f, ",")
  end
  return table.concat(out, "\n")
end

Export.KINDS = {
  { key = "loot", label = "Loot history (CSV)" }, { key = "warmarks", label = "Warmarks standings (CSV)" },
  { key = "attendance", label = "Attendance (CSV)" }, { key = "reserves", label = "Reserves (CSV)" },
  { key = "summary", label = "Raid summary (text for Discord)" }, { key = "roster", label = "Roster (CSV)" },
}

function Export:Build(kind, team)
  team = team or HSQ.Teams:Default()
  if kind == "loot" then
    local rows = { { "Date", "Item", "ItemID", "Winner", "Why", "Price", "Team", "Boss", "Raid", "Handed over" } }
    for _, x in ipairs(HSQ.LootLog:Entries()) do
      -- the recorded item ID first (a record may have no link), the link's second
      local id = x.item or x.id
      if type(id) ~= "number" then id = HSQ.Items.IdFromLink(x.link) end
      rows[#rows + 1] = { date("%Y-%m-%d %H:%M", x.t), x.link, id, x.to, x.why, x.price or 0, x.team or "", x.boss or "", x.zone or "", x.owed and "no" or "" }
    end
    return csv(rows)
  elseif kind == "warmarks" then
    local rows = { { "Player", "Warmarks", "Earned", "Spent", "Priority" } }
    for name, r in pairs(HSQ.Warmarks:Standings(team)) do rows[#rows + 1] = { name, r.bal, math.floor(r.ep), math.floor(r.gp), string.format("%.3f", r.pr) } end
    return csv(rows)
  elseif kind == "attendance" then
    local rows = { { "Player", "Attendance %", "Raids", "Standby" } }
    for name, a in pairs(HSQ.Raids:Attendance(team, 10)) do rows[#rows + 1] = { name, math.floor(a.pct * 100 + 0.5), a.attended, a.benched } end
    return csv(rows)
  elseif kind == "reserves" then
    local rows = { { "ItemID", "Item", "Player" } }
    local s = HSQ.Reserves:Sheet()
    for name, list in pairs(s and s.list or {}) do for _, x in ipairs(list) do rows[#rows + 1] = { x.id, x.link or "", name } end end
    return csv(rows)
  elseif kind == "roster" then
    local rows = { { "Name", "Level", "Class", "Rank", "Main", "Last seen" } }
    for _, m in ipairs(HSQ.Members:List()) do
      rows[#rows + 1] = { m.name, m.level, m.class, m.rankName, HSQ.Alts:MainOf(m.name), m.online and "online" or (m.lastSeen and date("%Y-%m-%d", m.lastSeen) or "") }
    end
    return csv(rows)
  elseif kind == "summary" then
    return self:RaidSummary(team)
  end
  return ""
end

-- A short raid report: bosses, loot, attendance (for Discord or guild chat).
function Export:RaidSummary(team)
  local raid = HSQ.Raids:ForTeam(team)[1]
  if not raid then return L["No raids recorded yet."] end
  local t = HSQ.Teams:Get(team)
  local lines = { string.format("%s - %s %s", t and t.name or "", raid.zone or "", date("%d %b %Y", raid.start)) }
  local bosses = {}
  for _, b in ipairs(raid.bosses) do bosses[#bosses + 1] = b.name or "?" end
  lines[#lines + 1] = L["Bosses: "] .. (#bosses > 0 and table.concat(bosses, ", ") or L["none"])
  local present = {}
  for _, s in ipairs(raid.snaps) do for _, n in ipairs(s.names) do present[n] = true end end
  local n = 0
  for _ in pairs(present) do n = n + 1 end
  lines[#lines + 1] = string.format(L["Raiders: %d"], n)
  for _, e in ipairs(HSQ.Session.Awards()) do
    if e.d.raid == raid.id then
      -- the item's name whenever it is known (a record may hold a stand-in link)
      local plain = HSQ.Items and HSQ.Items.Name and HSQ.Items.Name(e.d.link)
      if not plain then
        local id = HSQ.Items and HSQ.Items.IdFromLink and HSQ.Items.IdFromLink(e.d.link)
        plain = id and ("item " .. id) or "?"
      end
      plain = "[" .. plain .. "]"
      lines[#lines + 1] = string.format("  %s -> %s (%s)", plain, e.d.to, e.d.why or "")
    end
  end
  return table.concat(lines, "\n")
end

function Export:PostSummary(team)
  team = team or HSQ.Teams:Default()
  for line in self:RaidSummary(team):gmatch("[^\n]+") do Util.SendChat(line:sub(1, 250), "GUILD") end
end

-- One CSV line as a list of fields: quoted fields, doubled quotes inside them,
-- commas inside quotes. Unquoted fields are trimmed. Nil for a broken line (a
-- quote left open, or text after a closing quote).
function Export.ParseCsvLine(line)
  if type(line) ~= "string" then return nil end
  local fields, pos, len = {}, 1, #line
  while true do
    while line:sub(pos, pos):find("^[ \t]") do pos = pos + 1 end
    if line:sub(pos, pos) == '"' then
      local buf, i = {}, pos + 1
      while true do
        local q = line:find('"', i, true)
        if not q then return nil end -- the quote is never closed
        buf[#buf + 1] = line:sub(i, q - 1)
        if line:sub(q + 1, q + 1) == '"' then
          buf[#buf + 1] = '"'
          i = q + 2
        else
          pos = q + 1
          break
        end
      end
      fields[#fields + 1] = table.concat(buf)
      while line:sub(pos, pos):find("^[ \t]") do pos = pos + 1 end
      if pos > len then return fields end
      if line:sub(pos, pos) ~= "," then return nil end
      pos = pos + 1
    else
      local comma = line:find(",", pos, true)
      local raw = line:sub(pos, comma and comma - 1 or len)
      if raw:find('"', 1, true) then return nil end -- a stray quote
      fields[#fields + 1] = raw:match("^%s*(.-)%s*$")
      if not comma then return fields end
      pos = comma + 1
    end
  end
end

-- A player's name from an imported sheet, by the name rules (docs/NAMES.md):
-- the member's full name, or the name as written for someone outside the
-- guild. Nil when it is no name, or a first name that fits two members.
local function importName(text)
  local typed = Util.TypedName(text)
  if not typed then return nil end
  local M = HSQ.Members
  if M and M.Resolve then
    local full, why = M:Resolve(typed)
    if full then return full end
    if why == "ambiguous" then return nil end
  end
  return typed
end

-- Import reserves from CSV lines "itemID,...,player" (the reserves export, or
-- another sheet): the item ID from the first column, the player from the last.
-- A first row that is not an item ID is a header and is passed over. Returns
-- the number added and the rows skipped ({ line = number, text = line, why }).
function Export:ImportReserves(text)
  local n, skipped, first, lineNo = 0, {}, true, 0
  for line in (tostring(text or "") .. "\n"):gmatch("([^\n]*)\n") do
    lineNo = lineNo + 1
    line = line:gsub("\r$", "")
    if line:find("%S") then
      local fields = Export.ParseCsvLine(line)
      local idText = fields and fields[1] and fields[1]:match("^%d+$")
      local isHeader = first and fields ~= nil and fields[1] ~= nil and not idText
      first = false
      if not isHeader then
        local id = idText and tonumber(idText)
        local player = fields and #fields >= 2 and importName(fields[#fields])
        local ok, why = false, nil
        if id and id >= 1 and player then ok, why = HSQ.Reserves:Add(player, "item:" .. id) end
        if ok then
          n = n + 1
        else
          skipped[#skipped + 1] = { line = lineNo, text = line, why = type(why) == "string" and why or nil }
        end
      end
    end
  end
  return n, skipped
end

function Export:Show(kind)
  local W = HSQ.Widgets -- the screens load after this file
  local f = self.frame
  if not f then
    f = CreateFrame("Frame", "HearthsquareExport", UIParent, "BackdropTemplate")
    f:SetSize(560, 420)
    f:SetPoint("CENTER")
    HSQ.Widgets.Stack(f, "card")
    f:SetMovable(true); f:EnableMouse(true); f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    HSQ.Widgets.DialogBackdrop(f)
    HSQ.Widgets.Dim(f)
    table.insert(UISpecialFrames, "HearthsquareExport")
    local close = HSQ.Skin:CloseButton(f)
    close:SetPoint("TOPRIGHT", -4, -4)
    local opts = {}
    for _, k in ipairs(Export.KINDS) do opts[#opts + 1] = { value = k.key, label = k.label } end
    f.kind = W.Cycle(f, 260, opts, function(v) Export:Show(v) end)
    f.kind:SetPoint("TOPLEFT", 18, -18)
    local hint = W.Text(f, L["Select all (Ctrl+A) and copy (Ctrl+C)."], "GameFontDisableSmall")
    hint:SetPoint("LEFT", f.kind, "RIGHT", 10, 0)
    local scroll = W.Scroll(f)
    scroll:SetPoint("TOPLEFT", 18, -50)
    scroll:SetPoint("BOTTOMRIGHT", -36, 50)
    f.box = CreateFrame("EditBox", nil, scroll.child)
    f.box:SetMultiLine(true)
    f.box:SetAutoFocus(false)
    f.box:SetFontObject(ChatFontNormal)
    f.box:SetWidth(480)
    f.box:SetPoint("TOPLEFT")
    f.box:SetScript("OnEscapePressed", function() f:Hide() end)
    f.post = W.Button(f, L["Post summary to guild chat"], 200, function() Export:PostSummary() end)
    f.post:SetPoint("BOTTOMLEFT", 18, 16)
    self.frame = f
  end
  kind = kind or "loot"
  f.kind:SetValue(kind)
  local text = self:Build(kind)
  f.box:SetText(text)
  f.box:HighlightText()
  f.post:SetShown(kind == "summary")
  f:Show()
end

---------------------------------------------------------------------------
-- Loot disputes (anyone can raise one; officers see them in their dashboard)
---------------------------------------------------------------------------
Ledger:RegisterKind("dispute", {
  right = "self",
  validate = function(d, author) return type(d) == "table" and d.by == author and type(d.what) == "string" and #d.what <= 200 end,
})
Ledger:RegisterKind("disputedone", {
  right = "loot.run",
  validate = function(d) return type(d) == "table" and type(d.id) == "string" end,
})

function Export:Dispute(what) return Ledger:Add("dispute", { id = Util.NewId("d"), by = HSQ.Members.me, what = what }) end
function Export:ResolveDispute(id) return Ledger:Add("disputedone", { id = id }) end

function Export:OpenDisputes()
  local done = Ledger:Latest("disputedone", "id")
  local out = {}
  for _, e in ipairs(Ledger:Entries("dispute")) do
    if not done[e.d.id] then out[#out + 1] = { id = e.d.id, by = e.d.by, what = e.d.what, t = e.t } end
  end
  return out
end

---------------------------------------------------------------------------
-- Absence notes ("away 3-10 Dec")
---------------------------------------------------------------------------
Ledger:RegisterKind("away", {
  right = "self",
  validate = function(d, author) return type(d) == "table" and d.name == author and (d.note == nil or (type(d.note) == "string" and #d.note <= 80)) end,
})

function Export:SetAway(note) return Ledger:Add("away", { name = HSQ.Members.me, note = (note and note ~= "") and note or nil, t = Util.Now() }) end

function Export:Absences()
  local out = {}
  for name, e in pairs(Ledger:Latest("away", "name")) do
    if e.d.note and Util.Now() - e.t < 30 * 86400 then out[#out + 1] = { name = name, note = e.d.note, t = e.t } end
  end
  table.sort(out, function(a, b) return a.name < b.name end)
  return out
end

function Export:OnEnable()
  HSQ:RegisterSlash("export", function(rest) Export:Show(rest ~= "" and rest or nil) end, L["export loot, Warmarks, attendance, reserves or a raid summary"])
  HSQ.OfficerQueue = HSQ.OfficerQueue or {}
  table.insert(HSQ.OfficerQueue, function()
    if not HSQ.Permissions:Can("loot.run") then return nil end
    local items = {}
    for _, d in ipairs(Export:OpenDisputes()) do items[#items + 1] = string.format("%s: %s", d.by, d.what) end
    return L["Loot disputes"], items
  end)
end
