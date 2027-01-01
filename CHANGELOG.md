# Changelog

## 2.0.4 (2027-01-01)

### Added
- **Hearthsquare Loot, a new addon of its own:** the whole loot system in a window made only for loot. You do not need it. If you install it beside Hearthsquare, it runs the loot, Hearthsquare's loot buttons open it, and both keep the same records.
- **Loot council:** the loot master ticks who votes. They do not need to be officers, and it can change between two items. Raiders roll or press a button to show they want an item, with a note if they like, and the votes decide who gets it.
  - **One table for the council:** who wants it, how much, what they wear, what they won lately and how often they raid. The council can talk there without the raid reading it.
  - **You choose who sees the votes:** the council, the whole raid, or nobody but the count. You also choose what the raid is told about the winner.
- **Hard reserves in a live raid:** keep an item for the guild, for your raid team, or for the players you pick, beside any loot system. Hearthsquare looks through the raid and counts only their rolls. The raid is told at the start and when the item drops.
  - **Open to all:** if none of them is there or wants it, one click opens the item to everybody.

### Improved
- **Banners over Azeroth, inviting:** the invite page asks your guild who has the game when you open it, so guildmates show up in the list sooner.

### Fixed
- **Soft reserves, a second copy:** whoever won an item with their reserve can no longer win the next copy with the same reserve. It goes to the next player who reserved it.
- **Soft reserves, players who left:** an item reserved only by somebody who left the raid is open to everybody again.
- **Soft reserves after a reload:** a raider who reloads gets the sheet and the item that is up again, and the last minute for late reserves goes on when the loot master reloads.
- **Soft reserves by whisper:** talk such as "reserved that, thanks" is no longer taken for a reserve.
- **Head of Onyxia and Head of Nefarian:** both heads exist once for the Alliance and once for the Horde. A soft reserve on one now counts for the other.
- **Soft reserves, a new night:** your reserves of the last raid no longer show on the new sheet, closing a sheet closes it for the whole raid, and reserves sent in long before the raid stay.
- **The big banner for a milestone:** the word on its Whisper or Cheer button no longer hangs over the button's edge.

## 2.0.3 (2026-12-28)

### Fixed
- **Professions, wrong crafters:** members were listed under professions they do not have, for example one player as blacksmith, leatherworker, enchanter and tailor at once. Versions before 1.1.2 read a guildmate's profession from a link in the chat as your own and kept it. Now your character sheet decides: a main profession that is not on it is removed from your list by itself, and the guild is told.
  - **Guildmates on an older version:** what they still share by mistake is checked against the professions on their character sheet and not shown.
  - **A profession you dropped** leaves the list by itself too.
- **Artisan's Row and the Recipe book:** several professions were counted as one, for example "662 of 1999 recipes" on Cooking, Enchanting and Tailoring alike. Each profession has its own count again.

## 2.0.2 (2026-12-28)

### Changed
- **Banners over Azeroth, attacking:** every land you can attack is red now and shows your chance to take it. Click it, choose how many armies go, and press Attack.
  - **Your armies:** the armies you send fight until the land is yours or none of them is left, and those who are left move in. The question how many move in is gone. "One throw only" throws the dice once.
  - **Who attacks:** your strongest army beside the land is picked for you. Click a land of your own to choose another one.
  - **A list of attacks:** the panel beside the map lists every attack you can make, the best chance on top, each with its own Attack button.
  - **The game says why:** a click on a land you cannot attack tells you the reason. In the first round only wild lands can be attacked, and the game says so now.

### Fixed
- **Banners over Azeroth:** the picture of a battle stayed on the map after a throw that did not take the land, and you could not click the lands under it. It goes away by itself now, or with a click.

## 2.0.1 (2026-12-28)

### New
- **See what your party rolls:** the game's own loot roll cards show everybody in your party while the roll runs: two dice for Need, a coin for Greed, a red X for Pass, and the number. In a raid they show how many chose what, and the best roll.
  - **Who won:** one thin line at the top of the screen names the item, the winner and the number for a few seconds. Point at it to see everybody. When you win, the line stands under the game's own "You won!".
  - **Your way:** in the settings under Loot you can put the names beside the card, show the results with all names, only for your own rolls or only for blue items and better, or switch it all off.

### Changed
- **Be Prepared at a ready check:** the reminder is now a drawer that slides out from under the game's ready check window, in the same frame, with a picture for everything you miss. It slides back in when it is done.
- **The old roll window is gone:** the names on the game's own cards take its place. If you had it switched on, the game's roll cards are back.

### Fixed
- **Be Prepared:** the ready check reminder goes away as soon as you press Ready. It used to stay until everybody had answered. If you press Not ready it stays, so you can see what you are missing.

## 2.0.0 (2026-12-26)

### New
- **A new look:** Hearthsquare is wood, brass and parchment now. The halls stand in a menu along the top, and what does not fit is under More. Every page and every window has it, and your guildmates' names stand on planks in their class color. Nothing you saved has changed.
- **The old look is still there:** press "Switch to the classic look" in the What's new window (`/hsq news`) or in the settings under Appearance. The menu on the left and the color themes come back. You can change as often as you like; the interface reloads each time.
- **New paintings and icons:** every town, dungeon and raid has a new painting, and the halls have new painted icons and title pictures. Hyjal Summit, The Barrow Deeps, Alterac Valley, Warsong Gulch and Arathi Basin have a picture for the first time. All of it shows in both looks.
- **Banners over Azeroth:** a war game on the game's own world map. Lead one of eight armies, take the capitals and hold them. Open it from the Game Hall or with `/hsq banners`.
  - **43 lands:** Kalimdor and the Eastern Kingdoms, joined by roads, boats, zeppelins and the Deeprun Tram. Soldiers, riders and war machines stand on the map and march over it.
  - **Your turn:** place your fresh armies, attack with up to three dice, then march once. The battle shows both armies and the dice.
  - **Five ways to play:** The Eight Cities, The Short War, Alliance against Horde, Secret Orders and Last Banner Standing, on the whole world or on one continent, with two to four armies.
  - **Alone or together:** against the computer on Easy, Normal or Hard, or with up to three guildmates. In a war with guildmates two players seal every roll, so nobody can change the dice.
  - **It waits for you:** your own war is saved and goes on where you left it. The window closes when a fight begins and comes back after it. A war with guildmates ends when the table master reloads or logs out.
- **Game Hall:** a new page with a painting for every game. In Chess and Checkers you pick how good the computer is: Easy, Normal or Hard.
- **Raid loot:** a new way to run the loot of a raid, from one small black window. Open it with `/hsq raidloot`, with the button Raid loot in the Loot Office, or say yes when Hearthsquare asks (once, when you lead a raid or switch your group to Master Looter, never in a fight).
  - **Pick the rules:** main spec and off spec, +1, or soft reserves in any raid, and all of your guild's loot systems in a guild run. Each raid team remembers its choice.
  - **Run every drop:** press Roll now, or take the item along and roll later. Raiders with Hearthsquare get a small card with Main spec, Off spec and Pass. Everybody else types /roll, and both count the same. Second rolls and wrong numbers show in gray and do not count.
  - **Nothing is given by itself:** when the rolls end, the loot master sees every roll and confirms the winner, picks the next player, or rolls again. A tie gets a roll-off between the tied players.
  - **Hand it over:** straight from the boss, or later: a won item goes into the trade window by itself when you trade with the winner. You both still press Trade.
  - **Add and remove:** the plus puts an item from your bags on the list, and the cross takes one off after a question.
  - **Try it alone:** a practice raid with made-up raiders. Nobody hears of it and nothing is recorded.
- **Soft reserves by whisper:** raiders whisper `!sr` and an item, as a link or in plain words. `!sr info` answers with what they have. The leader sets how many each player gets, blocks items, and gives late players one more minute before the list closes.
- **Loot log:** who got what, from which boss, when, and how it was won. Open it with `/hsq lootlog` or on the History page of the Loot Office. It also keeps the blue and better items you saw in raids other people lead; those stay on your own PC.
- **Loot window style:** Plain, Gold trim, Painted or Full flare, in the settings under Loot. A second setting there gives the game's own loot window the black look. It is off until you switch it on.
- **Screenshots:** the game's message that the screen was captured is hidden now, so it is not in the way of your next picture. If a screenshot fails, the game still says so. To get the message back, switch off "Hide the screenshot message" in the settings under General.
- **Be Prepared, new consumables:** Forever's new flasks are in the list: Flask of Natural Accuracy, Natural Aggression, Natural Precision and Natural Swiftness, and Flask of Petrification. With them came 14 elixirs, 9 potions, 14 foods and drinks and 3 weapon oils that were missing, each with its recipe and materials.
- **Loot Atlas, with the Loot Data add-on:** The Drowned City, Krol'dok Stronghold, Alcaz Prison, Blackmaw Hold and Shaper's Terrace show what players saw drop there, with drop chances, and their quests.
- **Where to get a recipe, with the Loot Data add-on:** for every recipe you do not know, "My professions" says in one line where it comes from: a trainer with the skill you need, a vendor, a quest or a creature that drops it. Pick it to see them all, with level, zone and drop chance, and show only the recipes from trainers, vendors, drops or quests. In the Recipe book the button "Where to get it" shows the same for any recipe. A recipe nobody has a source for says so.
  - **In the scroll's tooltip:** one line with where it comes from. The switch is "Where a recipe comes from, in its tooltip" in the settings under Loot.
  - **For the chat:** Shift-click a source to put it into your chat.

### Changed
- **Be Prepared, not in the game yet:** the Zanza elixirs and eight other items cannot be had in Forever yet (they come with Zul'Gurub, Blackwing Lair and the Scourge invasion), so nothing offers them until they can. A list of yours or your guild's that names one keeps it.
- **Be Prepared, standard lists:** healers get Greater Mageblood Elixir and Lesser Mana Oil and casters Wizard Oil, in place of three items that are not in the game yet. Elixir of Greater Firepower is off the mage's list: in Forever it is the Elixir of Holy Power.
- **Notices:** in the new look, news shows as one small line at the top of the screen for a few seconds, and only one at a time. Windows that open by themselves no longer pile up. What you missed waits behind a number on the minimap button: click it to see who did what. The classic look keeps its notices and its box.
- **Windows:** whatever you open or click last is in front now. Your bags no longer disappear behind Hearthsquare.
- **Shopping list:** at the auction house it is made of the game's own window parts, so it fits beside the auction window.
- **Watchtower:** inside a dungeon or raid the map shows its painting instead of an empty page.
- **Drop-down lists:** they are as wide as their longest line now, so names in them are no longer cut.
- **Onyxia's Lair:** it is open in Forever, so the Loot Atlas and the lists of places show it again.

### Fixes
- **Loot Atlas:** the search over every item in the game did not find most items from Forever's own dungeons and raids. It finds them now.
- **Materials:** the four raid flasks, Major Healing Potion, Major Mana Potion and nine other consumables asked for the materials of Classic. They ask for what Forever asks now, for example 20 herbs for a flask and not 30.
- **Guild supplies:** when you traded with the player who gets them, the items did not go into the trade window by themselves. They do now.
- **Recipes:** many leatherworking patterns were counted as Tailoring, for example "Tailoring: 0 of 2 know it" on a pattern only leatherworkers use. Each pattern counts for its own profession now.
- **My professions:** a gathering skill could be days old, for example Herbalism 62 when you had 83, because it was only read when the profession's window was open. It shows your current skill now.
- **My professions:** the Transmutes that share one timer were listed one by one. They are one line now.
- **People I've Met:** the name of a player's guild was cut although there was room for it.
- **Shopping list:** what you buy at the auction house counts at once. Before, a line only changed when you took the item out of the mail. Until then the line says "5 bought, in the mail". An auction you only bid on counts when it reaches your bags.

## 1.1.2 (2026-12-23)

### New
- **Sounds:** one switch silences Hearthsquare: "All Hearthsquare sounds", first in the settings under General. Switched off, the notices, the town, the games, the main window and the tick boxes are all quiet. The other sound switches keep what you set, for when you switch it on again.
- **Recipe tooltips:** a recipe you can learn from (a recipe, a pattern, plans, a formula) says in its tooltip how many guildmates with that profession know it and who still needs it, for example "Alchemy: 1 of 3 know it" and "Still needs it:" with up to three names. It shows for a profession you do not have too. Only guildmates who shared their recipe list are counted. The switch is "Who knows a recipe, in its tooltip" in the settings under Loot.
- **Artisan's Row:** a new tab, Recipe book. Pick a profession to see every recipe of it with how many guildmates know it. Pick a recipe to see who knows it and who still needs it, with their skill: the ones who marked it as wanted come first, then the ones who can learn it now. You can show only the recipes nobody knows yet, the ones not everyone knows, the wanted ones, or the ones whose scroll you carry. A list older than a week says how old it is, and the page says how many guildmates keep professions private.
- **My professions:** "My recipes" lists every recipe the game has for your profession, with a tick for the ones you know and a cross for the ones you do not, and how many in the guild know each. Mark a recipe you do not know as wanted, and guildmates who find it see your name first. Nothing is announced.
- **Recipe scrolls you carry:** the Recipe book counts the recipe scrolls in your bags that a guildmate still needs, and the ones in your bank as it was when you last stood at it. Whisper opens a message to that guildmate with the question already written. You send it yourself.
- **My professions:** "Forget" on a profession's card removes Hearthsquare's saved list of a profession you dropped and tells the guild. It asks first, and your recipes in the game are not touched.

### Changed
- **Support report:** the window (`/hsq support`) now says where the report goes: leave it as a comment on Hearthsquare's CurseForge page. The address is written there too.
- **Shopping list:** click a line to select it. It gets a gold frame, and a minus, a plus and an x show on the line. Minus and plus change how many you want, a click on the number lets you type it, and the x takes the line off the list. Taking a line off the list asks first now, also from the right-click menu. At the auction house the click still searches for the item.

### Fixes
- **Shopping list:** the name of a line you still need could start with stray letters, like "|cBlackmouth Oil". It shows in the item's color now.
- **Shopping list:** beside the "Shop with Auctionator" and "Buy all" buttons the line "Click a line to search for it" was cut off. It takes two lines there now.
- **Shopping list:** a common item shift-clicked into the box stood there in white on the light box and could not be read. The box shows the item's name in dark letters now.
- **Shift-clicking an item into one of Hearthsquare's item boxes:** the game's small window that splits a stack opened as well when the item was a stack in your bags. It stays away now when the box took the item. With no Hearthsquare box clicked into, a shift-click splits a stack as always.
- **Professions:** a recipe could stand as "Nobody in the guild knows this yet" although a guildmate knew it, and a recipe a guildmate had just learned was not seen by the others. Recipe lists only travelled when somebody opened Artisan's Row while the crafter was online, and a new recipe was only noticed when the profession window was opened again. Now a learned recipe counts at once, your lists go to the guild by themselves shortly after they change, and every Hearthsquare asks the guild once after you log in. A guildmate on an older version is only as current as their last answer.
- **Professions:** a profession opened from a link in chat, the guild's view of a member's profession or a crafting window at an NPC could be read as your own and shared under your name. Only your own profession window is read now.
- **Artisan's Row:** how much of a profession the guild knows was counted from too few recipes ("2 of 2 recipes"). The count shows only when the game's whole recipe list for that profession is there.
- **Privacy:** switching "Share my professions" back on sends your lists to the guild at once. Before, they only went out when somebody asked.

## 1.1.1 (2026-12-13)

### Changed
- **Loot rolls:** Hearthsquare's roll window is now off until you switch it on. After this update the game's own Need, Greed and Pass frames are back for everybody who did not set the switch by hand. To use the window, switch on "Roll window" in the settings under Loot, or on its card in the "What's new" window (`/hsq news`).

## 1.1.0 (2026-12-13)

### New
- **People I've Met:** your own blacklist. Right-click a player and choose Add to blacklist, with a reason if you like. They get a red mark in the book and a red line in their tooltip, and you are warned when they are in your group or invite you. Only you see it: nothing is sent to anyone, and Hearthsquare never declines or removes a player by itself.
- **Support report:** a button on the About page (and `/hsq support`) makes a short report to copy into a bug report: the version, your settings and the last errors of Hearthsquare. It holds no names and is sent nowhere.
- **Shopping list:** a small window for the things you want to buy. Open it with `/hsq shop`, a Shift-click on the minimap button, or "Open as a window" on Be Prepared's Shopping tab. Keep up to ten lists of your own: shift-click an item into the box or type its name, pick from the catalog, or press "+ Shopping list" on a recipe or a crafting order in Artisan's Row to add what it takes. "For the raid" fills itself from Be Prepared. Every line counts your bags and your bank and ticks itself. At a vendor who sells something on a list the window opens by itself, with the price and a Buy button on each line and Buy all with the total; nothing is bought without your click. At the auction house a click on a line searches for it, and with Auctionator installed one button searches for the whole list. You can send a list to a guildmate, who is asked first, or write it into chat.
- **Your journey:** when a character reaches level 60, a window opens with the story of its road in numbers: the time played, the day, place and time of every tenth level, a bar for the time spent on each level, your fights and what killed you, your quests, dungeons and gold, and the five people you spent the most time in a group with. It waits until a fight is over, and in a dungeon a small notice says it is ready. Open it at any level with `/hsq journey`, "My journey" in the Hall of Legends or on your own character page, or the Hub's card. Only you see it. "Share with the guild" asks first, then posts one line in guild chat and lets guildmates with Hearthsquare open your numbers, without your companions. The game's own numbers cover the whole life of the character; days and places are kept from the day Hearthsquare is installed. The switch is "Your journey" on the Features page.
- **Player statistics:** your character page has a new Statistics tab, and the Hall of Legends a tab "My statistics": your numbers in four groups (the road of your levels, fighting and deaths, adventuring and gold, guild and friends), each with your place in the guild. You choose group by group what guildmates see on your page; the road starts private. Pin up to four numbers and they show as tiles on your Profile tab. People met, runs in a group and games are shown to you alone.
- **Talents on the character page:** a character page has a new Talents tab. It shows the build the player plays right now, tree by tree: every talent with its points, gold when it is full, green when it is started, grey when it is empty. Point at a talent to read it, Shift-click to link it in chat. The trees stand on the class's painting from the game's own talent window, a picture behind each tree. The Profile tab names the build in one line, for example "Protection (9 / 5 / 22)", and a click on it opens the tab. Your own talents go to everybody who may see your page, and only after you have closed the What's new window of this version, which says so. A new privacy switch, Share my talents, turns it off, and the page of a player who keeps them private says so. Players on an older version show no talents. `/hsq talents` prints what Hearthsquare read from the game.
- **Loot rolls:** a new window for the game's Need, Greed and Pass rolls in a party or a raid. Every item that drops gets a small card with the item, the time left, the three choices and one line that says how many chose what (in a raid also who leads). Point at a card to see who chose what and the numbers rolled. The winner shows for a moment, then the card leaves. In a fight only a thin strip shows, and the window comes up when the fight ends or when you click the strip. So that no item is lost, it also comes up by itself in a fight when a roll has 15 seconds left, or 30 when more than three items wait; close it and it stays away. Its sound is soft and never plays in a fight. An item of your Wishlist is marked with a star. You roll only with your own click. The switch is "Roll window" in the settings under Loot, and the gear on the window takes you there: switch it off and the game's own roll frames are back at once.
- **Milestones in big guilds:** in a guild with more than 50 members seen in the last 30 days, only the big moments pop up: level 60, a guild first kill and a recipe nobody else in the guild knows. The others make no notice and no sound and wait in the recent moments box. Your friends' moments always pop up. The new setting "Milestones: how many" under Notifications can show everything or only the big moments in any guild, and recipes have their own switch now. The gear on the recent moments box changes it quickly, and `/hsq moments` opens the box.
- **Loot Atlas:** Hyjal Summit shows the items the game lists for it. They stand under "Listed by the game" at the end of the raid's boss list until it is known which boss drops what, and no item is put on a boss by a guess.

### Changed
- **Milestones:** a notice now pops up just above the middle of the screen and stays five seconds (it stayed twelve, at the bottom of the screen). When it has gone by itself, the recent moments box opens at the right with that moment, so you can still read it, whisper or cheer. A notice you click away, or answer with Cheer or Whisper, does not go into the box. The big banner and the small notices take turns.
- **Loot Atlas:** the Quests tab is cleaner and tells you the whole quest. The list shows the game's own quest marks (you can take it, you are on it, ready to hand in, done, locked) and the quest's step in its chain; quests you have done go to the bottom. The quest's page shows the objective with what to bring or kill and who drops it, how to get the quest (who starts it and where, and what you need, each with a tick or a cross), the whole quest chain in order, the story, every reward with experience, money and reputation, and who in the guild is on it. It needs Hearthsquare Loot Data 1.0.9.
- **Right-click menu:** the menu on a player's name is longer everywhere in Hearthsquare. Add star, Write a note and Check if online for people in your book, Copy name, Ignore, Invite to the guild if you have the right, and Challenge to a game when their Hearthsquare is online.
- **Checkers:** a piece may stop after any jump. Click End move, or click the piece where it stands. A game with a player on an older version keeps the older rule, so both sides always agree.
- **Deathroll:** the winner shows on a red plate inside the number panel, and no roll is covered.
- **War Room:** each row of Readiness says how old its data is, and data older than 7 days is marked old.
- **Be Prepared:** "tonight" follows the raid you are recording, even with no event planned or with an event for another place.
- **Crowns:** six new rules. They start on one day for the whole guild, so every member's Hearthsquare counts the same way (16 December 2026, 00:00 UTC; older Crowns do not change):
  - The daily and weekly caps for deposit Crowns and a reward's limit per person count a main and its alts as one player.
  - A bounty nobody takes goes back to you after 30 days. The request stays open.
  - Officers can decline a finished request or crafting order instead of paying it. Nobody is paid and the bounty goes back.
  - A bounty can be at most as much again as the guild pays for that kind of help.
  - One activity pays at most 50 Crowns, and awards by hand give one member at most 100 Crowns a week.
  - One activity pays the same member up to 5 times a week (it was 3). Every guild moves to 5 on that day, also a guild whose settings still carry the old 3. A number the Guild Master chose stays, and they can change it at any time, back to 3 as well.
- **Loot session:** giving a Warmarks item to a player who did not answer asks each time: free, or for the price.
- **Loot session:** Give to a player takes anybody in your group, also a player who did not answer. Pick them from the new list beside Announce.
- **Loot session:** an item keeps the price it had when it went up, also when a price level is changed in the middle of the session.
- **Loot pop-up:** with more than five items up, Next items shows the others. Every item keeps its own time to answer.
- **Loot Office:** starting a session with a reserve sheet older than 12 hours asks first, because its reserves still count.
- **What's new:** after an update a window shows the new features once, the first time you log in. Each feature has a card with a Show me button that opens it, and a button brings you back. It waits until you are out of a fight or a dungeon. You can switch it off in the window or in the settings; the news stay there under What's new and with `/hsq news`.
- **Loot Atlas:** the quests that are new in WoW: Forever tell their story now, as the older quests do (with the Loot Data of this version).
- **Online count:** the title bar, the Tavern, the Town Square card and the painted town show one number now: the guild members online, you included. The card still lists the others under it.
- **Loot Office:** the Warmarks tab says so in one line when the team's charter does not use Warmarks.

### Fixes
- **Loot Atlas:** a boss or a raid whose loot nobody has seen yet now says "Loot not known yet" instead of "No items match", and a new raid is no longer called a dungeon.
- **Loot Atlas:** the search waits a moment after you stop typing, so the list no longer jumps with every letter. Choosing an armor type no longer lists weapons.
- **Loot session:** the Bid column shows a sealed bid as it counts, never more than the bidder has.
- **Loot Office:** pressing Escape on the "your guild data is behind" question closes it and starts nothing. It used to start the session.
- **Hall of Legends:** the Reputation tab could come up as an empty page the first time you opened it. It now shows at once.
- **Loot Atlas:** the five tabs above the item list ran over the window's edge when their counts were long. They now share the room. The armor and quality boxes show their choice whole.
- **Be Prepared:** in the "Add to my list" window the small line under each item sat on the item's name. On the Shopping tab the long line of "Everything together" ran into the row below.
- **Artisan's Row:** a profession with two cooldowns cut its lines off with "...". Its card is now as tall as its lines. The cooldown details said "Ready: Ready now".
- **Hall of Records:** the census said "1 tanks". It now says "1 tank", and the recruiting message too.
- **People I've Met:** a long guild name in capitals folded onto a second line.
- **Hall of Legends:** on the Dungeons tab a lone member's name was cut short with room to spare.
- **Watchtower:** the word "You" on the map sat on top of the name of a guildmate standing next to you. It is now above your pin.
- **Loot Office:** "Dispute this award" is greyed until you pick an award, and says why.
- **Hall of Legends:** on the Dungeons tab the short names above the columns ran into each other. They now keep a gap.
- **Settings:** a list box could cut its own choice off with "...". The boxes are now as wide as their longest choice.
- **Town Hall:** on "This week" the cards of one row are the same height, so there is no hole under a short one.
- **War Room:** Readiness no longer leaves an empty band above its tiles when there is no event to pick.
- **Loot Atlas:** a quest no longer lists a reward you choose a second time under "You will also receive".

## 1.0.9 (2026-12-11)

### Fixes
- **Notices:** nothing pops up in a fight any more. A notice that arrives in combat waits and shows when the fight ends.
- **Loot pop-up:** when loot goes up while you fight, a chat line says so and the window opens when your fight ends.
- **Sounds:** the notice sounds are softer and play less often. A small guild or friend notice plays the soft sound and the big banner one chime, and several notices at once make one sound. The ready check card of Be Prepared plays the soft sound too.

## 1.0.8 (2026-12-09)

### Fixes
- **Milestones:** a Hall of Legends title that changed hands showed an empty frame. The notice now shows the title's own picture.

## 1.0.7 (2026-12-09)

### New
- **Recent moments:** a small box keeps the latest moments of guildmates and friends on screen until you close it, so nothing is missed while you are away. Each line says who it was, how you know them and when, with Whisper and Cheer. It has its own switch under Notifications.
- **Loot Atlas:** the Quests tab lists every quest of a dungeon, for 23 dungeons, your side first: its level, objective, who gives it and where, where to hand it in, its rewards, and who in the guild is on it. It needs Hearthsquare Loot Data 1.0.7.
- **Character page:** a guildmate who is far away now stands there in 3D too: their race and body type in the gear they wear, built from what their Hearthsquare shares (face and hair are the game's default, the game does not share them). The painting stays when they keep their gear private or the game cannot dress the figure.

### Changed
- **Milestones:** a friend's big moment gets the big banner too, drawn in blue so it never looks like a guildmate's. Every notice now says how you know them: Guildmate, Guildmate and friend, Battle.net friend or Friend. Exalted and a profession at the top are big moments now. Notices have a Whisper button, stay longer, and each kind of moment has its own color.
- **Milestones:** two moments of one guildmate close together both stay in the timeline. A notice that waited out a fight is not shown if the guildmate made that kind private meanwhile. Your own moment is tried again when it could not be sent, and the loot question comes back when the game had no room to show it.
- **Party Deathroll:** leaving the group ends the table, so a new game can start in your next group. A player who missed a roll catches up with the caller instead of staying behind, and two sign-ups opened at once become one.
- **Town Square:** the holiday decorations are fewer, round, and keep clear of the building signs.

### Fixes
- **Character page:** a guildmate in your group who was too far away left an empty space. Their painting shows now, and their 3D character steps in by itself once you target them or come close. The 3D view on the card opens only when the character can be drawn.
- **Guild messages:** a guild message that waited in a dungeon could go to a guild you joined meanwhile. It never does now.

## 1.0.6 (2026-12-08)

### New
- **Milestones:** the guild gets a notice when a guildmate or a friend hits a big moment: every tenth level, an epic item or an item from their Wishlist, a profession at the top, a rare recipe, exalted with a faction, a promotion, a Hall of Legends title, and a banner for a guild first kill. Cheer back with one click. Each kind has a switch under Notifications; your own moments are told only as your Privacy choices allow, and you are asked once about loot. Guildmates need this version to send theirs.

### Changed
- **Loot Atlas:** the older dungeons show more of their loot: the dungeons' own items that players saw drop in WoW: Forever, and items the game itself lists on a boss. With Hearthsquare Loot Data 1.0.6 the drop chances are measured over more kills.

## 1.0.5 (2026-12-08)

### New
- **Chess:** a new game in the Game Hall, against a guildmate, a friend or the computer. Full rules with castling, en passant and promotion, painted pieces and a list of the moves. Both players need this version.
- **Party Deathroll:** one Deathroll for your whole party or raid on the game's own /roll. Players without Hearthsquare join by typing 1 in chat.
- **Deathroll:** the number spins, the bar falls, a skull for the loser and a banner for the winner. The check box Game animations turns it off.

### Changed
- **Checkers:** jumping is a choice. You may make another move instead; a piece that jumps still finishes its chain. At a table with a player on an older version the old rule stays.
- **Game Hall, How to play:** the page shows one game at a time, picked in a box at the top. The Checkers rules say that a jump is a choice.
- **Game Hall:** the line about sealed dice shows under Deathroll only.
- **Game Hall, Records:** a line says that games against the computer are not counted in the tiles.

### Fixes
- **Game Hall:** a player's name and the line under it were drawn too close. They no longer touch.

## 1.0.4 (2026-12-07)

### Changed
- **Game Hall:** in a game against another player, some players could not move a piece. The cause is not found yet. The Game Hall now writes down what happens at a table (clicks, moves and messages, with no names, on your own computer only), so a report can show what went wrong.

### Fixes
- **Checkers:** a move that was not taken left the picked piece marked. The board is now drawn again.
- **Hall of Legends, Dungeons:** the table only knew the bosses Hearthsquare had counted since it was installed. It now also reads the boss kills the game itself keeps for a character, so older runs show too.

## 1.0.3 (2026-12-06)

### Fixes
- **Right-click menu:** the line "Hearthsquare card" also showed in the menu of a creature or a pet, and a click on it could crash the game. The line now only shows for players.

## 1.0.2 (2026-12-06)

### Fixes
- **Dressing room:** with a Hearthsquare window open, a Ctrl-click on an item opened the game's dressing room behind the window, so nothing seemed to happen. The dressing room now comes to the front.
- **Dressing room in a fight:** in a fight, a Ctrl-click on an item in a Hearthsquare window did nothing and the chat said an action had failed because of an add-on. The dressing room now opens.

## 1.0.1 (2026-12-06)

### Fixes
- **Game Hall:** a move in a game between two players could fail to reach the other player, who then never got a turn. Moves are now always sent, and a lost move is sent again within seconds.

## 1.0.0 (2026-12-04)

The first full release. Everything since the beta is below.

### Getting started
- **The introduction:** short walks through Hearthsquare: your evening, settings, your own corner, loot, officers and the guild. Take them in any order and stop at any stop. Start them with `/hsq tutorial` or from Settings, Help.
- **First steps on the Hub:** a small card with things to try first: say hello in guild chat, sign up for an event, fill in your page, and for officers the To do list. Each one ticks itself.
- **Loot practice round:** try both loot windows with pretend items and pretend raiders. Nothing is sent, recorded or given. Start it from the Loot Office or the loot walk.
- **About:** the version, the licence, the data sources and the credits on one page. `/hsq about` opens it.

### New dungeons in the Loot Atlas
- **Four new Forever dungeons, filled in:** The Hall of Thanes, Ruins of Lordaeron, Excavation Site: Wetlands and City of Dalaran show their bosses and the loot players saw there, with drop chances. It comes with the Hearthsquare Loot Data add-on. Data from ForeverDB.net (https://foreverdb.net).
- **The other five new dungeons, listed:** The Drowned City, Krol'dok Stronghold, Alcaz Prison, Blackmaw Hold and Shaper's Terrace show their bosses and the items the game names for each. Nobody has measured drop chances there yet, so none are shown: the rows say "listed by the game". It is the game's own item data, read from EverlookDB.
- **Where an item comes from:** an item's tooltip says where it comes from outside dungeons: a rare spawn, a vendor or a zone. The older dungeons also show the new items Forever gives their bosses, marked "new in Forever", and the drops players saw there, marked "seen in Forever". Data from ForeverDB.net (https://foreverdb.net).
- **Dungeon and raid loot, checked boss by boss:** every table was gone over. Raid bosses that had lost their own items have them back (Zul'Gurub's priests, Razorgore, Vaelastrasz, Maexxna, Loatheb, Thaddius, the Ruins of Ahn'Qiraj), fights with several bosses show all their loot (Ring of Law, the Four Horsemen, the Twin Emperors), 15 summoned and rare bosses are new, and world drops, holiday items and random greens no longer crowd a boss's list.
- **Loads only when needed:** the game no longer reads the Loot Data add-on at login, only when the Atlas, a search or a tooltip first asks for it.
- **Search finds every item:** the "Every item in the game" entry is gone from the Loot Atlas: it was a list with no order and no reason to be there. Type a name in the search box instead and items from the whole game show up, wherever you are in the Atlas.
- **Paintings for the new dungeons:** all nine Forever dungeons have their own painted picture in the Loot Atlas, on event banners and in the group finder.

### Enchant quality
- **Best, Acceptable, Weak, Missing:** Be Prepared has a new Enchants tab. It shows every enchant you wear with your guild's verdict and what the guild rates as better for that slot and your role.
- **The guild decides:** Hearthsquare learns enchants from the gear guildmates share; nothing is typed in. Officers and Consumable Managers sort them into tiers per slot and role, and can require a slot.
- **Readiness:** a weak or missing enchant on a required slot counts against a raider on the Readiness tab, and the member card says which slot.

### Flowers
- **Who supplied the guild:** the Treasury's new Flowers tab lists every kind of item members put into the guild bank, who gave it and how much. Gold has its own line. It is read from the guild bank's own log when a member opens the bank.
- **You are told where your things came from:** when the guild hands you raid supplies, a bank request or a store order, a notice names who supplied it, with amounts, and who gave the materials. One button: Say thanks.
- **Say thanks:** one click thanks every giver of that hand-out. Each of them gets a small notice and their count goes up: "Thanked 14 times" shows on the member card and the social page.
- **Tonight's flowers:** an alert to everyone in the raid, inside Hearthsquare and never in chat, naming who supplied tonight's flasks and consumables. Officers choose: by itself when raid night begins, by hand, or off.
- **Providers:** a new board in the Hall of Legends (this week, this month, all time; by items supplied or by thanks), and "Tonight's raid was supplied by" in the Town Hall's This week.
- **Officers can correct the list:** add a giver, change an amount or take a line off. The officer's name and the time stay with every correction.
- **Your choice:** switch off "Name me when I supply the guild" under Settings, Privacy and you are shown as "a guildmate" everywhere, you are on no board, and thanks still reach you. Who received what is seen by the receiver and officers unless officers open it to the guild.

### Lighter and sturdier
- **Your saved data is safe on updates:** before a new version changes how your data is kept, Hearthsquare keeps one copy of it. If the change fails, your data stays exactly as it was and you are told. `/hsq data status` shows what is saved and `/hsq data restore` puts the copy back.
- **Nothing is dropped at login:** a loot session, a raid in progress and its Be Prepared night now wait until the game has named your guild. Before, a slow login could throw them away. A profession window that is still filling in no longer empties your recipe list, and one short roster no longer forgets your other characters.
- **A lighter login:** the game now reads only the text of your own language. An English game no longer reads five translations it does not use.
- **Loot sessions:** a raider could stop hearing the loot master after the loot master reloaded in the middle of sending. Short messages (item up, award, session ended) now always get through.
- **Fair loot, checked end to end:** with several items from one boss up together, each item's winner is worked out again after every award, so a raider who just paid no longer stays first in line for the next item. An award is saved for the guild before anything changes. Answers by whisper count only from players in the group. Nobody can bid Warmarks they do not have. A locked reserve sheet for a full raid is always saved, so the reserve bonus counts. Guild loot records are checked field by field on every member's addon.
- **Older saved data:** the Tavern, the Hall of Records, Artisan's Row and the Loot Office no longer stop on saved data from an earlier build that lacks newer fields.
- **A save from a newer version is never written to:** if you go back to an older Hearthsquare, or an upgrade of your data fails, the session runs on a copy and your saved file stays exactly as it was. You are told, and `/hsq data status` says so too.
- **Changing guild without a reload:** when a character leaves one guild and joins another in the same session, nothing of the first guild stays in memory: not its records, its roster, its rights or what was waiting to sync. Going back shows the first guild as it was.
- **One raid, one recording:** a second officer can no longer start a second raid for a team whose raid is already being recorded. The War Room says who records it and offers to take the recording over; it stays the same raid, and the first recorder's addon stops by itself.
- **A raid that could not be saved is not called saved:** ending a raid keeps it open when its end cannot be written for the guild, and says so. A boss kill that cannot be written at that moment is kept and written with the next record, and its notice says "not saved yet" until then.
- **Gear sharing switched off means off:** your gear is no longer part of your guild profile while "Gear sharing" is off. When a member asks to keep professions private, the professions inside gear copies that others keep are dropped and never passed on.
- **Inspecting:** if you change target before the game answers an inspection, the answer is thrown away. Before, the second player's gear could be kept under the first player's name.
- **Loot, collect first:** when "Collect first" runs out of time with records still missing, loot does not start by itself. You are told the data is still behind and choose: collect again, or start anyway.
- **Reserve sheets in parts:** a large sheet saved in several parts counts for the reserve bonus only when every part was saved. Before, a sheet whose second part failed gave some raiders their night and others not. Pressing Lock again saves the whole sheet.
- **A pick by hand that costs more than the player has:** in sealed bidding the loot master's own pick still pays at least the minimum bid. Before the award the question now says so: "It costs 10 Warmarks and Lia has 3: this puts them at -7."
- **One roll, one item:** with several items open, each of your rolls counts for one item, in the order you answered. Before, the first roll could fill two items and the second was lost. A roll made before the answer never counts, so nobody can roll first and answer only when the roll is good. Your addon sends your answer first and rolls right after.
- **Awarded, not handed over:** when the game refuses a master-loot hand-over (also silently: full bags, too far away), the item goes on the "To hand out" list for a trade.
- **Leaving the guild needs two looks:** a member is marked as gone only when two complete roster readings in a row lack them. One incomplete roster from the game no longer writes "left the guild".
- **Bank readings:** a guild bank tab whose reading could not be saved is tried again the next time, and a renamed tab or a new icon is shared too.
- **Shared bank tabs:** the Guild Master chooses which guild bank tabs the guild sees (Treasury, Contents, the Shared tabs button). Until they choose, every tab is shared as before. A tab taken out is no longer read by anybody's addon, and what was read before is hidden for everyone.
- **Deposit Crowns:** a payment for an older deposit that has left the bank's log no longer makes a new deposit of the same amount look paid. The list of deposits to pay uses the same day and week as the caps.
- **Event reminders:** an event moved to another time reminds again. A reminder in guild chat for "Molten Core 2" no longer counts as the one for "Molten Core".
- **Team leaders and their events:** a team's leader can delete the events they created for their team (and only those).
- **Weekly events keep their hour** across a change to or from summer time. With "Also in the game calendar", you are told that only the first date went into the game's calendar.
- **Exports:** the reserves CSV can be read back in (names with a surname, item names with a comma), skipped rows are reported, and the loot CSV keeps the item ID for records without a link.
- **A very slow login:** when the game takes minutes to name your guild, Hearthsquare keeps waiting. Before, it gave up after two minutes and a loot session, a raid in progress and its Be Prepared night did not come back.
- **Setup, run again:** `/hsq setup` opens on what your guild has now, not on the first setup's answers. Going through it without changing anything changes nothing, a list of what will change is shown before anything does, and "Yes" for gold deposits after an earlier "No" switches them back on.

### Small fixes from the first play-test
- **Loot Atlas, a place of its own:** the Loot Atlas has its own line in the menu, right under the Loot Office, with a page that shows the dungeons for your level and your loot lists. A gold button beside the search box opens the Atlas from every page.
- **Character page, new backdrops:** twelve paintings made for the page stand behind your character: a tavern hearth, a city gate at dusk, a forest clearing, a throne hall and more. Pick one under Edit my page, Scene. A town picture behind the character is no longer drawn too wide.
- **Artisan's Row, real pictures:** a recipe shows the picture of what it makes, not the game's gold W. A recipe the game has no name for takes the name of its item, and a recipe the game does not know at all is left out.
- **Be Prepared, pick from a list:** a button "Browse consumables" under My list, Keep on me and the Guild list opens a window with the consumables by kind and a search box. Click an item to add it, as many as you like. Typing an item number or shift-clicking an item still works.
- **Be Prepared, right-click a line:** right-click a line of your list to change how many you want or to take it off. Officers do the same on the guild's list.
- **Loot Atlas page, pictures:** every dungeon shows its painting in the list, and your loot lists have icons.
- **Loot Atlas, every item:** the page "Every item in the game" says what it is for and how far the game is with naming the items.
- **Be Prepared, keep on me:** a new tab for the consumables you like to carry for dungeons. Set how many of each you want, see what is in your bags and bank, and get a reminder at login, when you enter a dungeon or when something runs low. The list is yours alone.
- **Be Prepared, your role in sight:** a box "My role" sits on every Be Prepared tab. Your list, your shopping and the enchant advice follow it.
- **Be Prepared, shop and change:** on the Shopping tab you can change how many you want of a line or take it off your list. Members also read who sets the guild's requirements.
- **Raid teams, roles:** officers and raid leaders set the role each member raids in, on the Raid teams tab under "Roles".
- **Character page, your own light:** in "Edit my page" you choose how bright the backdrop is, the color of the light, and how large your character stands and which way it faces. Visitors see your page the way you set it.
- **Loot windows in front:** the loot window opened behind the main window and could not be clicked forward. It now opens in front and stays there.
- **Loot Charter, fully yours:** when you customize the loot rules you can now name them, click any rule to change what it is about and how the item is handed out, set the reserve bonus, say who gets banked items, and add a rule anywhere in the order. Members without the right to run loot are told who can change the rules.
- **Invite invites:** the Invite buttons (Friends' Hall, member card, character page, roster, group finder, Officers' Quarters) send the invite at once. They no longer only type the command into the chat box.
- **Right-click a name:** in any list, right-click a player for a small menu: Whisper, Invite to group, See their page, Member card, Add friend. Shift-click whispers.
- **Loot Atlas, dungeons only for now:** the classic raids are not in WoW: Forever, so the Atlas no longer lists them. The outdoor world bosses and the open world are out as well; they will come back in a place of their own. An item's tooltip still says where it comes from.
- **Welcome, step 2:** the list of what you share no longer overlaps, and the window is taller.
- **Smaller things:** the end card of a walk no longer writes over its minutes. The Game Hall's rules are shown in full. A long guild name stays inside its row in the Friends list. A member's card no longer says "Member since" the day Hearthsquare was installed.
- **Artisan's Row, Cooldowns:** recipes of one crafter that share a cooldown (ten Transmutes) are one row, "Transmute: Arcanite and 9 more", with the full list on hover.
- **Hall of Records:** the side panel of a picked member also shows raid attendance and the last three items they won.
- **Loot Atlas:** "New list" and "Rename" use the Atlas's own dialog, one at a time, not the game's pop-up.
- **Loot session:** a row with a suggested winner says why on hover.
- **Character page:** the header no longer reads "Warrior (Warrior)" when no spec is known.
- **Treasury, Request an item:** an empty slot instead of a red question mark before an item is picked. **Town:** a wider "More places" list.
- A faster start: about 200 translations per language that no page used any more are gone.
- **Guild families:** the hidden family channel is now kept out of the chat windows on this client too.
- **Bounty Board:** no more error on every mouse-over inside a dungeon or raid (the game hides who is under the mouse there; the board's tooltip line now stays quiet).

### Easier to read
- **Search opens the setting itself:** picking a setting in the title bar search opens Settings scrolled to that setting and marks it for a moment.
- **Text size (Settings, Appearance):** Small, Normal or Large text for the whole addon, in every theme. It changes at once; a `/reload` afterwards lets every page fit the new size. The window scale in Settings, General still sizes the whole window.

### Find anything
- **Search Hearthsquare:** one box in the title bar finds members, pages and tabs, settings, items and help while you type. Arrow keys and Enter work. `/hsq find <words>` does the same.
- **Roster, Group alts:** one row per player. The main's row shows "+2", the best level and item level, and "On <alt>" when only an alt is online; unfold it to see the alts.
- **Alt claims:** officers confirm or refuse who is whose alt, in the Officers' Quarters To do list or with "Set main" on a member card. A claim that is not confirmed is marked and never folded.
- **Event reminders:** a note 30 minutes (or 15 or 60) and 5 minutes before an event you signed up for, and "starts in 25 minutes" on the Hub. Event managers can let Hearthsquare post one reminder line to guild chat (off by default).

### You choose what runs
- **Features (in the left menu, by Settings):** a switch for each feature and four profiles: Everything (the default), Balanced, Raid night only and Minimal.
- **Off means off:** a feature you switch off handles no game events, sends and answers no messages and runs no timers. Its page says it is off, with a button to turn it back on. Nothing needs a reload.
- **The cost of each feature:** messages and time used in the last minute, beside every switch.
- **Always on:** the roster, rights, settings and the guild's records, so your guild's data stays whole. Loot can be switched off only after a warning.

### The guild's week
- **Town Hall, This week:** the week's boss kills, loot, who joined and who left, top contributors and what is coming. Step back up to eight weeks.
- **Post the summary to guild chat:** for members who may post news or manage events. It shows the lines first and asks.
- **What's new:** after an update, a short page of what changed. Always in Settings, Help, and by `/hsq news`.
- **Tab rows fit:** a row of many tabs now shrinks to the window instead of running off its edge.

### Raid night
- **War Room, Readiness:** one look before a raid. Every raider who signed up, with item level, missing enchants, Be Prepared state, attendance and one verdict: Ready, Almost, Not ready or No data. Not ready comes first. Members who keep gear or supplies private show as private, never guessed.
- **Post who is not ready:** raid leaders and officers can post the names and what is missing to raid chat (guild chat outside a raid). It shows the exact lines first and asks, and works at most once a minute.
- **Loot session, Time to answer:** the loot master can set 30, 60, 90 or 120 seconds (off by default). Every raider sees a countdown bar on the item. When the time is up the item stops taking answers; nothing is given out by itself.
- **Skip and Give more time:** the loot master can close answers for an item at once, or open it again. Once an item is closed the loot master sees who did not answer.

### Small additions (professions and titles)
- **Hall of Records, Census:** point at a profession to see the highest skill, who holds it and the members with their skill. Only members who share their professions are counted.
- **Titles in tooltips:** a guildmate's Hall of Legends title shows as one line on their game tooltip (Settings, General).
- **Recipes nobody knows:** item tooltips and Artisan's Row say "Nobody in the guild knows this yet" when no guildmate has learned a recipe, only where the guild's profession data is there (Settings, Loot).

### Chat, rebuilt
- **Tavern, Guild chat:** a black chat panel with green words, as guild chat should look. Lines read like chat, not like a table, and long messages wrap in full.
- **Bigger or smaller words:** the A+ and A- buttons change the text size of every chat view, in five steps.
- **Names in class colors,** with a crown by the Guild Master and a star by officers. Click a name for Whisper, Invite or the member card.
- **Item links work:** quality color, the tooltip when you point, a click as in the game's chat. Shift-click an item to put its link in your message.
- **Day lines and "New since you last looked":** you see at once where you stopped reading. A line that says your name gets a soft band.
- **Pop out:** the chat in its own window that you can move and resize. It stays open when Hearthsquare is closed and comes back after a reload.
- **Officer chat and Family chat** use the same view, each in its own color.

### You choose when guild data arrives
- **Settings, Guild data:** Automatic (as before), Light (nothing heavy in combat, in a dungeon or raid, or in the first minute after login) or Manual (only when you press Collect now).
- **Collect now** on the Hub, with when data last came in and a bar while it works.
- **Always live, whatever you choose:** loot sessions and answers, ready checks, raid night, game invites, and new records as they happen (an award, Warmarks, a sign-up).
- **Fair loot stays fair:** before a loot session the loot records are read in by themselves, and a loot master whose data is behind is told so first.
- **Numbers to decide by:** Settings, Storage shows the messages per minute and the time Hearthsquare used in the last minute. Heavy work is cut into small slices so a slow computer does not stall.

### Seven looks
- **Settings, Appearance, Theme:** choose the look of the whole addon. It applies after a reload, and a small card shows the look before you switch.
- **Hearthsquare:** leather and parchment, as before.
- **Modern:** dark slate, flat and clean, one teal accent, no ornaments.
- **Plain dark:** the same clean shapes in warm greys with the Hearthsquare gold.
- **Moonwood:** indigo wood, silver trim and a pale silver page.
- **Iron and brass:** forged iron, brass trim and a limestone page.
- **Warcamp:** dark hide, rust-red iron and bone.
- **Arcane library:** midnight blue, white marble and silver.
- Every look keeps the same layout and shapes, and every text is checked for contrast on its background. Your guild's tabard colors still work on top of any look.

### The page helper
- **A question mark on every page:** the gold question mark at the top right of each page, and in the title bar of the Loot Atlas, the loot window, the game window and the character page, says what the page is for, three things you can do there and a tip.
- **Tutorial:** the helper's Tutorial button walks through the page's real controls one by one, with the control lit and a short line beside it. It never presses anything for you, and it picks up where you stopped.
- **Every page and tab has its own help** (78 in all), in all five languages. "All help" lists them with a tick on the tutorials you finished.
- **A gentle start:** one hint the first time, then a small gold dot on pages you have not read. Settings, Help turns the dots off or resets the tutorials. `/hsq help` opens the help for the page in view.

### Small additions
- **Loot Atlas:** a tick "Only what I can use" hides armor and weapons your class cannot equip. It is remembered per character.
- **Be Prepared, My list:** a green mark on lines the guild supplies for you, with how many per raid night.
- **Hall of Legends, Boards:** a "Most prepared" board.
- **Member card:** it has the question mark and its own tutorial now.

### Easier to understand
- **Words explain themselves:** point at Warmarks, Crowns, Kudos or a Presence word (Stalwart, Regular, Wanderer) on a tile or a column head and one sentence says what it is.
- **Dark buttons say why:** every button you cannot press yet tells you the reason when you point at it.
- **The left menu** shows a short line under each hall's name when the window is wide.
- **Your own row** carries a gold line and "(You)" on the boards of the Hall of Legends.
- **Plainer labels:** "Painted town" and "Choose cards" on Town Square, "See my page" in Friends' Hall, "1. Your role" and "2. Your answer" on events, "Away for a while...", "Whose list" on Be Prepared, "Did not pass" for trials.
- **Raid teams:** a tick "Everyone in the guild" in place of an empty list that silently meant everyone.
- **Be Prepared:** one line says what Required, Recommended and Optional mean.
- **Watchtower:** the first line says who can see where you are, with a link to the privacy settings.
- **Ranks and Rights:** a gold bar shows when ticks are not saved yet.
- **Officers' Quarters:** every button says what it will do, and declining a bank request or paying out Crowns asks first.
- **Storage:** each clear button says whether it clears only on this computer.

### Clearer pages
- **Tavern, Who's around:** members in groups by what they are doing, with Whisper, Invite and one button to ask who wants to group.
- **Game Hall:** Play says who can play; buttons you cannot use yet are hidden.
- **The Hub:** the two columns balance, and the Next raid card takes your answer on the spot.
- **Loot Atlas:** a banner strip, short list lines, dungeon facts, a plain "No recorded loot" and a dimmed page behind the window.
- **War Room, Events:** a month view, role icons, and the banner carries the title and date.
- **Be Prepared:** plainer words, sketches on empty tabs, and a member picker in place of typed names (also in the officers' Bulk Actions).
- **Character page:** the painted class figure in a gold frame when the live model cannot be shown, and a button to loot and attendance.
- **Friends' Hall:** pictures of people, folded kudos, and a clearer People I've Met.
- **Watchtower:** Whisper and Invite wake up when you pick someone; "Mobile app" is its own line, not a place; Roll call counts who is in a dungeon or raid and who is in a city.
- **Hall of Legends:** cards scroll whole; dungeons have short names under their pictures; Gear lists everyone, says when ranks are tied and shows the guild's standouts; My legend shows the next three titles within reach.
- **Officers' Quarters:** item icons on disputes and store orders; a trial can end with "Did not pass" or get "Extend one week", and its details show attendance, loot, kudos and the sponsor's note.
- **Ranks and Rights:** clearer tick boxes, a tooltip on every tile and one line that says how rights work.
- **Town Hall:** towns in whole rows with facts about each (landmarks, who is there now); ranks as low cards with names; a guild log that says who invited whom and folds repeated actions into one line; a "Good to know" card and copyable links on Guild info.

### New art
- **Hearthsquare has its own crest:** a gold house with a hearth fire in its doorway on a crimson medallion, in the title bar and as the addon's icon.
- **Three more painted towns:** Booty Bay, Gadgetzan and Everlook.
- **Painted banners** at the top of the Tavern, the Game Hall, the Watchtower and the Hall of Legends.
- **Events that are not a raid get a picture too:** guild meetings, PvP nights and social events. The Loot Atlas has pictures for "My loot lists" and "Every item".
- **Checkers is painted:** a wooden board and carved ivory and crimson pieces, with a gold crown on kings.

### Fixes after the first play-test
- **Item names always arrive:** loot lists, the loot window, the Hub and the Loot Office show an item's real name as soon as the game has it, and say "Unknown item" when the game does not know it.
- **Your loot answer shows at once:** the button you chose turns gold, the row says what you answered, and you can still change it. Items the loot council decides say that no roll is needed.

### Full names
- **Every character is known by first name and surname** ("Neo Andersons"), everywhere: roster, raids, loot, Warmarks, Crowns, pages and People I've Met. Before, only the first name was kept, so two guildmates who share a first name were treated as one person.
- Typing a name accepts the full name, or the first name alone when only one member has it.

### The Hub
- **The home page opens on the Hub:** eleven cards (next raid, who's around, news, your week, loot, professions, groups, legends, Be Prepared, games, officer desk), big ones on the left and small ones on the right, each with a button into its section.
- **Change cards:** choose which cards you see and in what order, or take a set for your role (Raider, Crafter, Officer, Everything).
- **Hub or Town:** a switch in the top right corner flips between the Hub and your guild's town. Your choice is remembered.

### Be Prepared (War Room)
- **Your raid checklist:** flasks, elixirs, potions, food and more for your class and role, each Required, Recommended or Optional, ticked from your bags and bank. Default lists and 18 boss presets ship as a starting point.
- **Three layers:** the addon's defaults, the guild's list (officers and Consumable Managers edit it; what they mark Required is locked) and your own extras.
- **Shopping list:** what you still miss, the materials, and who in the guild can craft it.
- **Reminders:** a small card with a sound at a ready check when something Required is missing, a line at the pull, a warning before a flask, elixir or food runs out, and a notice on raid day for consumables left in your bank. Each can be switched off.
- **Records and streaks:** who came prepared is noted per raid night. Everyone sees streaks ("Most prepared"); officers and managers see the detail, and you decide who else may see yours. Only Required items break a streak; anyone who could not be checked is unknown, never unprepared.
- **Consumable Manager:** a supply plan (who the guild supplies with what), hand-out by trade (the items go into the trade window, you click Trade), delivery records, and guild stock with low-stock warnings.
- A new right "Manage raid supplies" and a new privacy switch "Share my raid supplies" (counts of checklist items only, never your whole bags).

### People I've Met
- **Online at a glance:** a green dot, level and zone for anyone in the book who is a guildmate or on your friends list, and an "Online now" filter.
- **Add friend** and **Check** buttons on a person's card (Check asks the game whether that player is online).

### Town Square
- **Flags on the buildings:** the black box at the top is gone. A building flies a small flag when it has something for you: guildmates online, unread news, the next raid (it pulses in the last hour), open reserves, loot you won, contracts, groups, a cooldown that is ready, a filled store order, a title that changed hands, a game invite or your turn, and things waiting for an officer. The signpost counts places with news. Can be switched off in Settings.
- **Plaques say what they open** ("Loot Office", "War Room"); the building's own name is in the tooltip. Building names are written out properly.

### Hover card
- **Point at a guildmate in any list** to see a card: class, level, rank, where they are, item level, attendance, Warmarks, time in the guild, titles, professions, and your own note.
- **You and them:** items they want that are on your lists, what they plan today, what they can craft for you, the group they are in, the dungeon quests you share, and where you met.
- A mark and a line from the guild store show beside and under their name. What a member keeps private stays off the card. Can be switched off in Settings.

### Dungeon quests
- **Quests tab in every dungeon of the Loot Atlas:** the quests the guild knows there, who is on each, how far they are and who is ready to hand in. "Look for a group" opens the group finder.
- Guildmates share their dungeon quests only if they allow it (a new privacy switch). The Watchtower roll call says who is out in a group and where.

### Hall of Legends
- **Seven tabs:** Legends, Boards, Dungeons, Gear, PvP, Reputation and My legend, with one period switch for all.
- **Lately:** who took which title from whom, and how long each title has been held.
- **Dungeons:** a ledger of every dungeon and raid against every member, counted by each member's own Hearthsquare from this version on.
- **Gear and PvP boards**, a **Reputation** board (shared only if a member allows it), and **Head to head**: compare yourself with any guildmate.

### Artisan's Row
- **Find a crafter by what you need:** type part of an item or recipe name; each answer lists its crafters, online first, with skill, cooldown and materials. Post an order or whisper from there.
- Professions show how many of the game's recipes the guild covers. Item tooltips say which guildmates can craft the item.

### Crowns
- **A set amount for every activity:** officers no longer type an amount. They pick a member and an activity (event attended, hosting an event, leading a group, mentoring, helping the guild, donating materials, recruiting, writing a guide, winning a contest) and the guild's list sets the Crowns. One activity pays the same member at most three times a week.
- **The Guild Master sets the list:** Treasury, Economy shows what every activity pays: raid nights, Loot Atlas finds, gold deposits, contracts, crafting orders and the awards by hand. The Guild Master clicks a line to change its number; nobody else can. Every member's addon works out the Crowns itself, so a record that claims more pays no more: a contract pays only its helpers, deposits stay under the caps, and a free amount counts only from the Guild Master.
- **Corrections stay:** a correction by the Guild Master keeps counting when the guild gets a new Guild Master.
- **A paid job stays paid:** every member's addon works out what a contract or crafting order pays from the job itself: the helpers its poster confirmed, the guild's amount and the bounty set aside. The poster cannot cancel a job after it was paid, and a job cancelled first is never paid.
- **Crowns earn themselves:** raid nights (standby included), Loot Atlas finds and three first steps pay from the guild's own records, within weekly limits. Officers can still award by hand and change the numbers.
- **The Treasury explains it:** how to earn, your week so far, what you earned and spent lately, and standings.
- **Cosmetics in the store:** a page frame, a mark beside your name and a line under it. They are yours the moment you buy them and you choose them in the page editor.
- Raids and finds from before 30 November 2026 pay nothing, so the update does not pay out a guild's whole history at once.

### People I've Met
- **A private book in Friends' Hall** of the players you group and trade with: where you met, the dungeons and raids you ran together, your own note and a star. A line from it shows in the player's tooltip.
- It stays on your computer and is never sent. Whispers are only counted, never read. You can forget one person or everyone, or switch it off under Privacy.

### Game Hall
- **Deathroll and Checkers** against a guildmate or friend, with invites, a game window, records per opponent and a How to play tab.
- The dice are sealed by both players before a game starts, so neither can change a roll. Games are free: nothing is staked.

### Pop-ups in the new look
- **Loot session window:** an Items card and an answers table with class icons, the suggested winner marked, and columns only for what the item uses. Giving an item by hand is now: pick the player, press Give, confirm.
- **Raider's pop-up:** one small card per item with large answer buttons. **Member card:** cards for About, Notes, Officer tools, Gear and Recent loot.

### Wording
- A pass over every page's text: plurals read right at one ("1 Crown", "1 item"), headings are capitalised the same way everywhere, and the "Lvl" column is "Level".

### Fair loot
- **Balanced prices:** each raid team's price level is worked out from its own last raids, so that what a raid earns in a night is about what its loot costs. Winning moves you down the line; waiting moves you back up. An officer confirms a new level with one click, or the team can set it to automatic.
- **Daily fade:** the weekly fade is taken a little each day, so no raid night counts for more than another. Changed settings only apply forward.
- **Sealed bids:** bids go to the loot master alone and are shown to everyone once the item is awarded. Minimum bid of half the item's price; nobody can bid more than they have.
- **Options:** one Warmarks item a night, off spec at 25% or 50% of the price, +1 counts per raid, week or season.
- **Reserve bonus** counts each raid once, and only raids you were in.
- **How it works:** a new Loot Office tab with your Warmarks, your place in line, this week's prices, the rules in order and recent awards. The raider pop-up shows the price before you answer.

### Loot Atlas
- **Every item once:** an item that several bosses drop is listed one time and says so ("3 bosses - up to 2% chance", "Also: Hamhock, Bazil Thredd"). Hovering an item lists every boss and dungeon that drops it. Item counts are now true counts.
- **Tabs in every dungeon:** Gear, Recipes, Other and Everything, each with its count. Gear opens first; recipes and world drops no longer bury the boss loot.
- **Boss headings:** "All bosses" is grouped under a heading per boss, in the order you meet them, best chance first.
- **Your own loot lists:** make named lists for your character ("Pre-raid set", "Molten Core") beside the Wishlist, up to 20 lists of 60 items. An "Add to" picker in the Atlas chooses the list. "My loot lists" in the Atlas shows a list grouped by dungeon, ticks what you have collected, and can rename, delete, share as a code, load a code, or make a list your Wishlist.
- Your own lists are private; the Wishlist stays the one list the guild sees. Adventurers' Gate can show any of your lists, and a library list can be saved as your own.
- **The nine new WoW: Forever dungeons are listed** (Hall of Thanes to Shaper's Terrace) with their levels and zones, marked "new in Forever". Their bosses and loot fill in as your guild runs them: no open source has that loot yet.
- **World bosses** (Azuregos, Lord Kazzak and the four Emerald Dragons) are a place in the Atlas with their loot (Loot Data add-on).
- The banner title reads on the painting, and "1 item" is no longer "1 items".

### Settings, Ranks & Rights and Storage
- All three pages rebuilt in the new look: settings by category with search, the rights grid with headings and an unsaved-changes note, and storage with a bar per section.

### New pages
- **Loot Office, War Room and Treasury rebuilt** with cards, stat tiles, item pictures and labelled boxes. The War Room shows role meters and a sign-up table with class icons; the Treasury has a gold-over-time chart and a proper form for adding store rewards; the loot master's desk scrolls.
- **Tavern:** "Who's around" fits any guild size and scrolls.
- Tabs fit their words in every language, the picked row stays marked, and thin lines no longer vanish at some UI scales.

### Raid night
- **Undo award**, **re-roll the tie**, **change your answer**, and a loot session that survives a reload. Ending a session closes everyone's pop-ups.
- Ties on Warmarks go to the roll. A second copy of an item on a corpse is added by itself. Whisper answers `1` and `2` work.
- Team leaders can end their raids. A raid, a Crown payout or a bank deposit can only be paid once.
- **Alts link by account:** your characters on one account become main and alts by themselves.

### Fixed
- Warmarks standings broke after each award. Profession lookups got no answer. The New event form closed while typing. A charter being customised was thrown away. The loot master tab didn't scroll. The tutorial opened off screen.
- A profession with no name could appear in Artisan's Row and the census (read from a profession window that was still opening). It is no longer saved, and old ones are removed at login.
- Character page: tile labels were cut off ("Achieve..."), and a member with many titles got a wall of text. Labels now fit, and the Titles line names three and counts the rest.
- Loot Atlas: a grey box sat on top of a dungeon's painting.

## 1.0.0-beta (2026-11-29)

First public beta. Everything planned for 1.0 is in.

### New look
- **Hearthsquare look:** dark tooled leather and gold window frames, a gold-icon menu with a crimson highlight, clean parchment pages with Morpheus headings and gold rules, crimson, stone and parchment buttons, leather pop-ups and toasts.
- **Readable everywhere:** text on parchment uses dark ink colors, and text on leather keeps the game's light fonts.
- **Plain look still available:** Settings > Hearthsquare look (or Lite mode set to *Always on*) switches back to the game's standard windows.
- **Painted town maps:** Town Square shows your guild's town (20 towns plus the Friends Hearth) as an illustrated map. Buildings get gold markers with parchment plaques, sections the town has no building for get a signpost, and the Base Builder works on the painted map.
- **Painted dungeon and raid plates** head the Loot Atlas and the War Room's event banners. Empty lists show small ink sketches.
- 48 new gold icons for sections, roles and actions.

### Loot
- **Loot Atlas** (`/hsq atlas`): every vanilla dungeon and raid, boss by boss, with item pictures, drop chances, slot, armor and quality filters, a search of every item in the game, and painted headers.
- **Hearthsquare Loot Data** (a separate, optional GPL download): full loot tables from the CMaNGOS Classic DB. A drop turns green ("confirmed on Forever") once someone in your guild loots it, and drops Forever has that vanilla didn't are added automatically.
- **Drop info everywhere:** loot sessions, the raider's loot pop-up, the reserve sheet and wishlists show where each item drops, its chance, and whether it's confirmed.
- **Pick from the Atlas:** reserves, hard reserves, wishlists and Today's Plans can all choose from the Loot Atlas.

### Guild families
- The Guild Master chooses what the family shares: chat, raids and calendar, points (Warmarks, Crowns or both) and the town.
- Shared Warmarks count in loot decisions for raiders from other guilds in the family. A combined family standings list is in Town Hall > Family.
- One shared town: one guild hosts it, and the others follow it (same faction or neutral).

### Fixes
- **Shift-clicking items into Hearthsquare's boxes now works on WoW: Forever.** The game routes links through a newer function.
- File paths in the TOC use forward slashes, so the addon also loads on macOS.
- Checked against Forever's own UI source with the new WoW tools. Memory use and rolls use the client's own functions.
