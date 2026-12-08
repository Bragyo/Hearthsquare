-- One shared table of one-sentence explanations for the words a new player meets
-- (Warmarks, Crowns, kudos and the Presence words). Pages hang the sentence on the
-- word wherever it stands: HSQ.Glossary.Attach(frame, "warmarks") for a frame,
-- HSQ.Glossary.AttachLabel(fontString, "presence") for a label. Tiles (W.StatTile)
-- and table column heads (W.List) look their label up here by themselves.
local _, HSQ = ...
local L = HSQ.L
local Glossary = {}
HSQ.Glossary = Glossary

-- key = { word as shown (the English), the sentence }. Written from what the code
-- does: Loot/Warmarks.lua, Economy/Crowns.lua, Social/Pages.lua, Guild/History.lua.
-- (The sentences are looked up through L at the time they are shown.)
Glossary.ORDER = { "warmarks", "crowns", "kudos", "presence", "stalwart", "regular", "wanderer", "away" }
Glossary.WORDS = {
  warmarks = "Warmarks",
  crowns = "Crowns",
  kudos = "Kudos",
  presence = "Presence",
  stalwart = "Stalwart",
  regular = "Regular",
  wanderer = "Wanderer",
  away = "Away",
}

-- The sentence for a key (translated), or nil.
function Glossary.Text(key)
  if key == "warmarks" then return L["The guild's raid points. Earned by raiding, spent on loot, and a little fades each day."] end
  if key == "crowns" then return L["The guild's reward coins. Earned for raid nights, deposits and contracts, spent in the guild store."] end
  if key == "kudos" then return L["A thank you from one player to another. You can give one per person per day."] end
  if key == "presence" then return L["How often someone is around: the days seen in the last 30. Stalwart is 18 or more, Regular 6 or more, Wanderer 1 or more."] end
  if key == "stalwart" then return L["Presence: seen on 18 or more of the last 30 days."] end
  if key == "regular" then return L["Presence: seen on 6 to 17 of the last 30 days."] end
  if key == "wanderer" then return L["Presence: seen on 1 to 5 of the last 30 days."] end
  if key == "away" then return L["Presence: not seen in the last 30 days."] end
  return nil
end

-- The key for a word as shown on a page (the English or its translation), or nil.
function Glossary.KeyFor(text)
  if type(text) ~= "string" or text == "" then return nil end
  for _, key in ipairs(Glossary.ORDER) do
    local en = Glossary.WORDS[key]
    if text == en or text == L[en] then return key end
  end
  return nil
end

-- Show the sentence for a word at a frame. Returns true when one was shown.
function Glossary.Show(owner, key)
  local text = Glossary.Text(key)
  if not text or not GameTooltip then return false end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  GameTooltip:SetText(L[Glossary.WORDS[key]], 1, 0.82, 0)
  GameTooltip:AddLine(text, 1, 1, 1, true)
  GameTooltip:Show()
  return true
end

-- Hang the sentence on a frame (it gets mouse-over).
function Glossary.Attach(frame, key)
  if not frame or not frame.HookScript then return end
  if frame.EnableMouse then frame:EnableMouse(true) end
  frame.glossaryKey = key
  frame:HookScript("OnEnter", function(self) Glossary.Show(self, self.glossaryKey) end)
  frame:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- Hang the sentence on a label (a font string): a small frame over it takes the mouse.
function Glossary.AttachLabel(fs, key, parent)
  if not fs or not fs.GetParent then return nil end
  local host = parent or fs:GetParent()
  if not host or not CreateFrame then return nil end
  local over = CreateFrame("Frame", nil, host)
  over:SetAllPoints(fs)
  Glossary.Attach(over, key)
  return over
end
