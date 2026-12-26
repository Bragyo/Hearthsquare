-- The Town Square section, the home page: the Hub (UI/HubView.lua) with the
-- player's cards, or the painted town (UI/TownView.lua). The setting "Home
-- page" says which; a button in the corner of each flips to the other.
local _, HSQ = ...
local MainWindow = HSQ.MainWindow

local ICON = "Interface\\Icons\\"

-- Which of the two is asked for and can be shown: "hub" or "town".
local function homeView()
  local view = HSQ.Settings:Get("homeView")
  if view == "town" and HSQ.TownView then return "town" end
  if HSQ.HubView then return "hub" end
  return HSQ.TownView and "town" or nil
end

local function squareBuild(body)
  -- both views are built the first time they are shown (see onShow)
  body.Refresh = function()
    local view = homeView()
    if view == "town" then HSQ.TownView:Refresh() elseif view == "hub" then HSQ.HubView:Refresh() end
  end
  -- with a controller, left and right flip between the Hub and the town, the
  -- way they move between another page's tabs (see MainWindow:PadTab)
  body.tabs = { buttons = { { key = "hub" }, { key = "town" } }, selected = homeView() }
  function body.tabs:Select(key)
    if key ~= "hub" and key ~= "town" then return end
    self.selected = key
    HSQ.Settings:Set("homeView", key)
  end
end

MainWindow:RegisterSection({
  id = "square", order = 10, icon = ICON .. "INV_Misc_Rune_01",
  label = "Town Square", line = "Guild news, tonight's raid and who's around",
  build = squareBuild,
  onShow = function(body, page)
    local view = homeView()
    local town, hub = view == "town", view == "hub"
    body.tabs.selected = view
    if town and type(body.townFrame) ~= "table" then body.townFrame = HSQ.TownView:Build(body) end
    if hub and type(body.hubFrame) ~= "table" then body.hubFrame = HSQ.HubView:Build(body) end
    if type(body.townFrame) == "table" then body.townFrame:SetShown(town) end
    if type(body.hubFrame) == "table" then body.hubFrame:SetShown(hub) end
    if HSQ.MainWindow.hall then
      -- the new look: the page's name stays on its beam, whatever is under it (UI/HallFrame.lua)
      if page.help and HSQ.HelpPanel then HSQ.HelpPanel:PlaceMark(page.help) end
    elseif page and page.header then
      -- the town fills the whole page; the Hub sits under the page title
      page.header:SetShown(not town); page.subheader:SetShown(not town)
      if page.rule then page.rule:SetShown(not town) end
      body:ClearAllPoints()
      if town then body:SetAllPoints(page)
      else
        if page.rule then body:SetPoint("TOPLEFT", page.rule, "BOTTOMLEFT", 2, -10)
        else body:SetPoint("TOPLEFT", page.subheader, "BOTTOMLEFT", 0, -12) end
        body:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
        -- the way to the town and the card picker, at the right of the page title
        if hub then HSQ.HubView:Anchor(page) end
      end
      -- the question mark sits left of "Change cards" (Hub) or "Hub" (the town)
      if page.help and HSQ.HelpPanel then
        local left = hub and HSQ.HubView.frame and HSQ.HubView.frame.changeBtn
          or town and type(body.townFrame) == "table" and body.townFrame.listBtn or nil
        HSQ.HelpPanel:PlaceMark(page.help, left)
      end
    end
    if town then
      HSQ.TownView:Refresh()
      HSQ.TownView:Intro()
      if HSQ.Settings:Get("townSound") then HSQ.PlaySound(852) end
    elseif hub then
      HSQ.HubView:Refresh()
    end
  end,
})

-- War Room (order 50) and Loot Office (order 60) live in UI\WarRoom.lua and UI\LootOffice.lua.

