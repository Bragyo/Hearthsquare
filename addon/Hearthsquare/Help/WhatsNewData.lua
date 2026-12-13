-- What's new: the feature cards of each version, newest first. Written by hand at each
-- release, four to nine cards, from the changelog's "New" lines and its bigger
-- "Changed" lines. The small fixes stay in the changelog. Plan: docs/WHATSNEW-PLAN.md.
--
-- A version: { version =, date = "2026-12-31" (set at the release), cards = { ... } }
-- A card:
--   id        a short name (for the tests)
--   icon      a game icon
--   title     the feature's name
--   text      two or three lines: a text, or a function that gives one
--   open      "Show me": opens the feature. Leave it out when there is nothing to open.
--   settings  keys of the feature's own switches (toggles of Core/Settings.lua), shown on the card
--   right     the card is only for players with this right (Core/Permissions.lua)
local _, HSQ = ...
local L = HSQ.L

-- Opens a page of the main window, on one of its tabs when the page has them.
local function page(id, tab)
  local MW = HSQ.MainWindow
  if not MW then return end
  MW:Open(id)
  local p = MW.pages and MW.pages[id]
  local bar = p and p.body and p.body.tabs
  if tab and bar and bar.Select then bar:Select(tab) end
end

HSQ.WhatsNewData = {
  {
    version = "1.1.0", date = "2026-12-13",
    cards = {
      {
        id = "rolls", icon = "Interface\\Icons\\INV_Misc_Dice_01",
        title = L["Loot rolls: a window for Need, Greed and Pass"],
        text = L["Every item that drops gets a small card with the time left and one line of counts. Point at a card to see who chose what. In a fight only a thin strip shows, and the window comes up by itself when a roll is about to run out. You roll only with your own click. The window is off until you switch it on, here or in the settings under Loot."],
        settings = { "rollWindow" },
      },
      {
        -- (this card is the notice the talents wait for: Guild/Talents.lua, Talents:Noticed)
        id = "talents", icon = "Interface\\Icons\\Ability_Marksmanship",
        title = L["Talents on the character page"],
        text = L["A character page has a new Talents tab: the build its owner plays, tree by tree. Your own talents go to everybody who may see your page, starting when you close this window. To keep them to yourself, switch it off here or in the settings under Privacy."],
        settings = { "share.talents" },
        open = function()
          local SP = HSQ.SocialPage
          if not (SP and SP.Show and HSQ.Members.me) then return end
          SP:Show(HSQ.Members.me)
          if SP.frame and SP.frame.tabs then SP.frame.tabs:Select("talents") end
        end,
      },
      {
        id = "journey", icon = "Interface\\Icons\\INV_Misc_Map_01",
        title = L["Your journey to 60 and your statistics"],
        text = L["At level 60 a window tells the story of your road in numbers: time played, a bar for each level, your fights, quests, dungeons and gold. Open it any time with /hsq journey. Your character page has a new Statistics tab, and you choose what guildmates see."],
        open = function() HSQ.HandleSlash("journey") end,
      },
      {
        id = "shopping", icon = "Interface\\Icons\\INV_Misc_Bag_10",
        title = L["Shopping list: a small window for what you need"],
        text = L["Keep lists of what you want to buy. Every line counts your bags and your bank. At a vendor the window opens by itself with a Buy button on each line, and nothing is bought without your click. Open it with /hsq shop."],
        open = function() HSQ.HandleSlash("shop") end,
      },
      {
        id = "quests", icon = "Interface\\Icons\\INV_Misc_Book_09",
        title = L["Loot Atlas: every quest in full"],
        text = L["A dungeon quest now shows its whole chain, what you need before you can take it, what to bring or kill, and its rewards. The Barrow Deeps and Hyjal Summit are in the list of raids."],
        open = function()
          local B = HSQ.LootBrowser
          if not B then return end
          B:Open()
          -- the Quests tab needs a dungeon: pick one when none is open
          if not B.questsOffered and B.Select and HSQ.Atlas and HSQ.Atlas:Instance("The Deadmines") then
            B:Select("The Deadmines")
          end
          B:SelectTab("quests")
        end,
      },
      {
        id = "milestones", icon = "Interface\\Icons\\Achievement_Reputation_01",
        title = L["Milestones: a calmer notice"],
        text = L["A notice now pops up just above the middle of the screen for five seconds, then the recent moments box opens with it. A notice you click away does not go into the box. In a big guild only the big moments pop up. Open the box with /hsq moments."],
        open = function() HSQ.HandleSlash("moments") end,
      },
      {
        id = "people", icon = "Interface\\Icons\\INV_Misc_GroupNeedMore",
        title = L["A private blacklist and a longer name menu"],
        text = L["Right-click a player's name anywhere in Hearthsquare: whisper, invite, write a note, copy the name and more. Put a player on your blacklist and you get a warning when they join your group or invite you. Nobody else sees your list."],
        open = function() page("friends", "people") end,
      },
      {
        id = "crowns", icon = "Interface\\Icons\\INV_Misc_Coin_02",
        title = L["Crowns: fairer rules"],
        text = function()
          local text = L["Alts count together with their main. A bounty comes back after 30 days when nobody takes the request. Officers can decline a finished request. One activity pays 50 Crowns at most."]
          local from = HSQ.Crowns and HSQ.Crowns.V109_FROM
          if type(from) ~= "number" then return text end
          return text .. " " .. string.format(L["The new rules start for everyone at the same moment: %s, your time."], HSQ.Widgets.When(from))
        end,
        open = function() page("treasury", "crowns") end,
      },
      {
        id = "lootsession", icon = "Interface\\Icons\\INV_Box_02", right = "loot.run",
        title = L["Loot sessions: more control for the loot master"],
        text = L["Give an item to anybody in the group, also to a player who did not answer, free or for its price. An item keeps the price it had when it went up. The loot pop-up shows Next items when more than five are up."],
        open = function() page("loot") end,
      },
      {
        id = "support", icon = "Interface\\Icons\\INV_Misc_Note_01",
        title = L["Something broke? A report to copy"],
        text = L["The Support report puts what a bug report needs into one text, with no names in it. You find it in the settings under About, or with /hsq support."],
        open = function() if HSQ.Support and HSQ.Support.Show then HSQ.Support:Show() end end,
      },
    },
  },
}
