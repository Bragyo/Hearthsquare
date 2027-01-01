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

-- The live loot of a raid: what runs, or its set-up (with Hearthsquare Loot installed, its window).
local function raidLoot()
  if HSQ.RaidLoot:Active() then HSQ.RaidLootWindows:ShowList() else HSQ.RaidLootSetup:Open() end
end

HSQ.WhatsNewData = {
  {
    version = "2.0.4", date = "2027-01-01",
    cards = {
      {
        id = "lootaddon", icon = "Interface\\Icons\\INV_Misc_Bag_10",
        title = L["Hearthsquare Loot, a new addon of its own"],
        text = L["The whole loot system in a window made only for loot. You do not need it: everything works here as before. If you install it beside Hearthsquare, it runs the loot, Hearthsquare's loot buttons open it, and both keep the same records."],
      },
      {
        id = "council", icon = "Interface\\Icons\\INV_Scroll_03",
        title = L["Loot council for your raid"],
        text = L["The loot master ticks who votes, and it does not have to be officers. Raiders roll or press a button to show they want an item. The council sees what they wear and what they won lately, talks it over, and its votes decide."],
        open = raidLoot,
      },
      {
        id = "hardreserves", icon = "Interface\\Icons\\INV_Misc_Key_03",
        title = L["Hard reserves in a live raid"],
        text = L["Keep an item for the guild, for your raid team, or for the players you pick, beside any loot system. Only their rolls count, and the raid is told at the start and when the item drops. If none of them wants it, one click opens it to everybody."],
        open = raidLoot,
      },
    },
  },
  {
    version = "2.0.2", date = "2026-12-28",
    cards = {
      {
        id = "bannersattack", icon = "Interface\\Icons\\INV_BannerPVP_02",
        title = L["Banners over Azeroth: attacking is easy now"],
        text = L["Every land you can attack is red and shows your chance to take it. Click it, choose how many armies go, and press Attack. Those who are left of them move in. Click a land of your own first when you want to say who attacks, or pick from the new list beside the map."],
        open = function() HSQ.BannersWar:Open() end,
      },
    },
  },
  {
    version = "2.0.1", date = "2026-12-28",
    cards = {
      {
        id = "rollnames", icon = "Interface\\Icons\\INV_Misc_Dice_01",
        title = L["See what your party rolls"],
        text = L["The game's own loot roll cards now show everybody in your party: two dice for Need, a coin for Greed, a red X for Pass, and the number. When an item is won, one thin line at the top of the screen says who got it. Hearthsquare's own roll window is gone. More choices are in the settings under Loot."],
        settings = { "rollLine" },
      },
    },
  },
  {
    version = "2.0.0", date = "2026-12-26",
    cards = {
      {
        id = "newlook", icon = "Interface\\Icons\\INV_Misc_Map_01",
        title = L["A new look, and the old one is one click away"],
        text = L["Hearthsquare is wood, brass and parchment now, with every hall in a menu along the top. What does not fit is under More. Nothing you saved has changed. If you like the old look better, press the button at the foot of this window, or use the settings under Appearance."],
        open = function() page("square") end,
      },
      {
        id = "paintings", icon = "Interface\\Icons\\INV_Misc_Spyglass_03",
        title = L["New paintings and icons everywhere"],
        text = L["Every town, dungeon and raid has a new painting, and the halls have new painted icons. Raids and battlegrounds that had no picture have one now. They show in both looks."],
        open = function() page("townhall", "town") end,
      },
      {
        id = "banners", icon = "Interface\\Icons\\INV_BannerPVP_02",
        title = L["Banners over Azeroth: a war game on the world map"],
        text = L["Pick one of eight armies and fight over 43 lands of Kalimdor and the Eastern Kingdoms, with dice, boats and zeppelins. Play the computer alone, or invite up to three guildmates. Your war is saved, so you can go on later. It closes by itself when a fight begins."],
        open = function() HSQ.BannersWar:Open() end,
      },
      {
        id = "gamehall", icon = "Interface\\Icons\\INV_Misc_Dice_01",
        title = L["A new Game Hall"],
        text = L["Every game has its own painting now, and one click picks it. In Chess and Checkers you choose how good the computer is: Easy, Normal or Hard."],
        open = function() page("games", "play") end,
      },
      {
        id = "raidloot", icon = "Interface\\Icons\\INV_Box_02",
        title = L["Raid loot: one black window for the loot master"],
        text = L["Pick the rules first: main spec and off spec, +1, soft reserves, or your guild's own rules. Then run every drop from one small window: roll, check the rolls, confirm the winner, hand it over. Nothing is given before the loot master confirms. Try it alone with a practice raid."],
        settings = { "raidLootAsk" },
        open = function() HSQ.HandleSlash("raidloot") end,
      },
      {
        id = "lootlog", icon = "Interface\\Icons\\INV_Misc_Book_09",
        title = L["Loot log: who got what, and when"],
        text = L["Every item from your raids, by raid night and boss: who got it, when, and how it was won. It also keeps the blue and better items you saw in raids other people lead. Those stay on your own PC."],
        open = function() HSQ.HandleSlash("lootlog") end,
      },
      {
        id = "notices", icon = "Interface\\Icons\\INV_Misc_Bell_01",
        title = L["One small notice at a time"],
        text = L["In the new look, news shows as one small line at the top of the screen and leaves by itself. Pop-ups no longer pile up. What you missed waits behind a number on the minimap button: click it to see who did what."],
        settings = { "milestones", "milestones.box" },
      },
      {
        id = "auction", icon = "Interface\\Icons\\INV_Misc_Bag_10",
        title = L["Shopping list at the auction house"],
        text = L["At the auction house your shopping list is now made of the game's own window parts, so it looks like it belongs beside the auction window."],
      },
      {
        id = "screenshot", icon = "Interface\\Icons\\INV_Misc_Spyglass_02",
        title = L["No more text over your screenshots"],
        text = L["The game's message that the screen was captured is hidden now. If a screenshot fails, the game still says so. Switch this off to get the message back."],
        settings = { "hideScreenshotText" },
      },
    },
  },
  {
    version = "1.1.2", date = "2026-12-23",
    cards = {
      {
        id = "recipebook", icon = "Interface\\Icons\\INV_Misc_Book_11",
        title = L["Recipe book: who in the guild knows what"],
        text = L["Artisan's Row has a new tab with every recipe of a profession: how many guildmates know it, who they are, and who still needs it. Recipe lists now travel by themselves, so a recipe a guildmate just learned shows up for everybody."],
        open = function() page("artisans", "book") end,
      },
      {
        id = "myrecipes", icon = "Interface\\Icons\\INV_Misc_Note_02",
        title = L["My recipes: mark the ones you want"],
        text = L["The tab My professions lists every recipe of your profession, with a tick for the ones you know. Mark a recipe as wanted, and guildmates who find its scroll see that you need it. It goes to the guild only when you share your professions."],
        open = function() page("artisans", "mine") end,
      },
      {
        id = "scrolls", icon = "Interface\\Icons\\INV_Scroll_03",
        title = L["Recipe scrolls say who needs them"],
        text = L["Point at a recipe, a pattern or plans: the tooltip says how many guildmates know it and who still needs it. The Recipe book also counts the scrolls in your bags that a guildmate could use."],
      },
      {
        id = "shopping", icon = "Interface\\Icons\\INV_Misc_Bag_10",
        title = L["Shopping list: change a line with a click"],
        text = L["Click a line and it shows a minus, a plus and an x: fewer, more, or off the list. Click the number to type it. Texts that could not be read are fixed too."],
        open = function() HSQ.HandleSlash("shop") end,
      },
      {
        id = "sounds", icon = "Interface\\Icons\\INV_Misc_Bell_01",
        title = L["One switch for all sounds"],
        text = L["Switch it off, here or in the settings under General, and Hearthsquare plays no sounds at all. Your other sound switches keep what you set."],
        settings = { "allSounds" },
      },
      {
        id = "hyjal", icon = "Interface\\Icons\\INV_Box_02",
        title = L["Loot Atlas: the first loot of Hyjal Summit"],
        text = L["Many items of the raid now stand under the boss they belong to, and the older dungeons have more drops and better chances. For this you need the free Hearthsquare Loot Data add-on, version 1.1.2 or newer."],
        open = function() if HSQ.LootBrowser then HSQ.LootBrowser:Open() end end,
      },
    },
  },
  {
    version = "1.1.0", date = "2026-12-13",
    cards = {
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
        text = L["The Support report puts what a bug report needs into one text, with no names in it. Copy it and leave it as a comment on Hearthsquare's CurseForge page. You find it in the settings under About, or with /hsq support."],
        open = function() if HSQ.Support and HSQ.Support.Show then HSQ.Support:Show() end end,
      },
    },
  },
}
