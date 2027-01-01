-- The page helper's texts, one entry per help key (docs/SCREENS-PLAN.md, C5 and C6).
-- Every text is written out as L["..."] so the string tools find it.
-- Rules: one or two short sentences, at most 200 characters, no dashes,
-- exactly three "can" lines, each starting with a verb.
-- Pages still without texts are listed in tests/help_spec.lua (STILL_TO_WRITE).
local _, HSQ = ...
local Help, L = HSQ.Help, HSQ.L

-- Be Prepared has its own row of sub-tabs inside the War Room's tab.
Help:SubTabs("warroom.prepared",
  function()
    local shell = HSQ.BePrepared and HSQ.BePrepared.shell
    return shell and shell.current
  end,
  function(key)
    local shell = HSQ.BePrepared and HSQ.BePrepared.shell
    if shell and shell.Select then shell:Select(key) end
  end)

---------------------------------------------------------------------------
-- Town Square
---------------------------------------------------------------------------
Help:Add("square.hub", {
  title = L["Hub"],
  purpose = L["Your guild at a glance: the next raid, news, who is online and what waits for you."],
  can = {
    L["See the next raid and your sign-up."],
    L["Jump to any hall with a card's button."],
    L["Choose which cards you see."],
  },
  tips = { L["Press Painted town to see the painted town instead."] },
  waits = L["this page fills when your guild has raids, news and people online."],
  steps = {
    { at = "hub.raid", text = L["The next event you can join, and whether you signed up."] },
    { at = "hub.button", text = L["Each card opens its hall."] },
    { at = "hub.change", text = L["Pick the cards that matter to you."] },
    { at = "hub.collect", text = L["When guild data last came in. Collect now fetches it at once, whatever Guild data in Settings says."] },
    { at = "hub.town", text = L["Swap between the cards and the painted town."] },
    { at = "main.menu", text = L["Every hall of the guild is here."] },
  },
})

Help:Add("square.town", {
  title = L["Painted town"],
  purpose = L["The guild's town as a painting. Each flag is a hall."],
  can = {
    L["Click a flag to enter a hall."],
    L["Read a flag's plaque for what is new there."],
    L["Go back to the cards."],
  },
  tips = { L["Officers choose the town in Town Hall, Town."] },
  steps = {
    { at = "town.flag", text = L["A flag is a hall. A number on it means something new."] },
    { at = "town.more", text = L["Halls that have no building on this map."] },
    { at = "town.hub", text = L["Back to the cards."] },
  },
})

---------------------------------------------------------------------------
-- War Room
---------------------------------------------------------------------------
Help:Add("warroom.events", {
  title = L["Events"],
  purpose = L["Raids and other events, and who is coming."],
  can = {
    L["Sign up with your role."],
    L["See who else signed up."],
    L["Create an event, if you are an officer."],
  },
  tips = { L["The button Away for a while... tells the officers when you are gone for more than one night."] },
  waits = L["this page fills when an officer creates an event."],
  steps = {
    { at = "events.list", text = L["Pick an event."] },
    { at = "events.roles", text = L["How many tanks, healers and damage dealers are in."] },
    { at = "events.role", text = L["Pick your role first."] },
    { at = "events.answers", text = L["Then your answer. You can change it any time."] },
    { at = "events.signups", text = L["Everyone's answer."] },
    { at = "events.new", text = L["Officers create a new event here."] },
  },
})

Help:Add("warroom.prepared.mine", {
  title = L["My list"],
  purpose = L["What to bring to the next raid, and what you already packed."],
  can = {
    L["See what is missing."],
    L["Add an item of your own."],
    L["Change how many you want."],
  },
  tips = { L["Required items are checked at the ready check. Recommended and Optional never count against you."] },
  waits = L["this page fills when there is a list for your class."],
  steps = {
    { at = "prep.mine.tiles", text = L["Missing Required items, what is still in your bank, and missing Recommended ones."] },
    { at = "prep.role", text = L["Your role, on every sub-tab. Change it here."] },
    { at = "prep.mine.list", text = L["Each line: the item, how strongly it is asked for, and how many you have."] },
    { at = "prep.mine.form", text = L["Add your own item or change a count."] },
    { at = "prep.mine.save", text = L["Saves the line on your own list."] },
  },
})

Help:Add("warroom.prepared.keep", {
  title = L["Keep on me"],
  purpose = L["The consumables you like to carry for dungeons, and how many you have."],
  can = {
    L["Set how many of each item you want to keep."],
    L["See what is in your bags and your bank."],
    L["Get a reminder when something runs low."],
  },
  tips = { L["This list stays on this computer. Nobody else sees it."] },
  waits = L["this page fills when you add your first item."],
  steps = {
    { at = "prep.keep.tiles", text = L["Lines that are stocked, running low and out."] },
    { at = "prep.keep.list", text = L["Each line: the item, what you carry and what you want."] },
    { at = "prep.keep.form", text = L["Add an item or change a count."] },
    { at = "prep.keep.remind", text = L["Pick when you want to be reminded."] },
  },
})

---------------------------------------------------------------------------
-- Tavern
---------------------------------------------------------------------------
Help:Add("tavern.around", {
  title = L["Who's around"],
  purpose = L["Who is online right now, and where they are."],
  can = {
    L["See who is in your zone."],
    L["Point at a name for a guildmate's card."],
    L["Click a name, then whisper, invite, or ask the guild who wants to group."],
  },
  tips = { L["The mobile app counts as online."] },
  waits = L["this page fills when guildmates are online."],
  steps = {
    { at = "tavern.tiles", text = L["How many are online, in your zone, and on the app."] },
    { at = "tavern.actions", text = L["Click a name below, then use these buttons."] },
    { at = "tavern.grid", text = L["Names are grouped by where they are. Point at one for a card."] },
    { at = "tavern.tabs", text = L["Guild chat and officer chat are one click away."] },
  },
})

Help:Add("tavern.guild", {
  title = L["Guild chat"],
  purpose = L["Read and write guild chat without leaving the window."],
  can = {
    L["Read what was said while you were busy, from the line that says what is new."],
    L["Write to the whole guild, with item links that work."],
    L["Search old lines, make the words bigger, or give the chat its own window."],
  },
  tips = { L["Lines are saved from the day you start using Hearthsquare."], L["Point at an item link for its tooltip. Shift-click one to put it in your message."] },
  waits = L["this page fills when somebody speaks in guild chat."],
  steps = {
    { at = "tavern.guild.search", text = L["Find a word or a name in the saved lines."] },
    { at = "tavern.guild.size", text = L["Make the words smaller or bigger. Every chat view follows."] },
    { at = "tavern.guild.list", text = L["Newest at the bottom. Click a name to whisper, invite or see the member card."] },
    { at = "tavern.guild.input", text = L["Type here and press Enter."] },
    { at = "tavern.guild.popout", text = L["Lift the chat into its own window. It stays open when Hearthsquare is closed."] },
  },
})

Help:Add("tavern.officer", {
  title = L["Officer chat"],
  purpose = L["Read and write officer chat without leaving the window."],
  can = {
    L["Read what the officers said."],
    L["Write to the officers, with item links that work."],
    L["Search old lines, make the words bigger, or give the chat its own window."],
  },
  tips = { L["This tab shows only for ranks that may read officer chat."] },
  needs = L["Officers only: your rank must be allowed to read officer chat."],
  waits = L["this page fills when somebody speaks in officer chat."],
  steps = {
    { at = "tavern.officer.search", text = L["Find a word or a name in the saved lines."] },
    { at = "tavern.officer.size", text = L["Make the words smaller or bigger. Every chat view follows."] },
    { at = "tavern.officer.list", text = L["Newest at the bottom. Click a name to whisper, invite or see the member card."] },
    { at = "tavern.officer.input", text = L["Type here and press Enter."] },
    { at = "tavern.officer.popout", text = L["Lift the chat into its own window. It stays open when Hearthsquare is closed."] },
  },
})

Help:Add("tavern.communities", {
  title = L["Communities"],
  purpose = L["The game's communities you belong to, and who is online in them."],
  can = {
    L["See your communities."],
    L["Pick one to see its members."],
    L["Open the game's own Communities window."],
  },
  tips = { L["This page only reads. Write in the game's Communities window."] },
  waits = L["this page fills when you are in a community."],
  steps = {
    { at = "tavern.communities.list", text = L["Your communities, with how many are online."] },
    { at = "tavern.communities.members", text = L["Pick a community and its members show here."] },
    { at = "tavern.communities.open", text = L["Opens the game's own Communities window."] },
  },
})

Help:Add("tavern.family", {
  title = L["Family chat"],
  purpose = L["Chat with every guild in your guild family."],
  can = {
    L["Read what other guilds in your family said."],
    L["Write a line to all of them."],
    L["See which guild each line came from, and search old lines."],
  },
  tips = { L["Guilds that share a family code share this chat. The Guild Master sets it up in Town Hall."] },
  waits = L["this page fills when your guild is in a guild family."],
  steps = {
    { at = "tavern.family.list", text = L["Newest at the bottom, with the guild each line came from. Click a name for a menu."] },
    { at = "tavern.family.size", text = L["Make the words smaller or bigger. Every chat view follows."] },
    { at = "tavern.family.input", text = L["Type here and press Enter."] },
    { at = "tavern.family.popout", text = L["Lift the chat into its own window. It stays open when Hearthsquare is closed."] },
  },
})

---------------------------------------------------------------------------
-- Hall of Records
---------------------------------------------------------------------------
Help:Add("records.roster", {
  title = L["Roster"],
  purpose = L["Every member of the guild in one list."],
  can = {
    L["Sort the list by any column."],
    L["Point at a name for a quick card."],
    L["Click a row to see that member, then whisper or invite."],
  },
  tips = { L["Use View to switch between saved views of the roster."], L["Tick Group alts under mains to see one row for each player."] },
  waits = L["this page fills when the guild roster has been read."],
  steps = {
    { at = "records.roster.search", text = L["Type a name, a zone or a note."] },
    { at = "records.roster.view", text = L["Switch between saved views of the roster."] },
    { at = "records.roster.table", text = L["Click a column head to sort. Point at a name for a card."] },
    { at = "records.roster.group", text = L["Tick to fold alts under their mains. Click the plus beside a name to see them."] },
    { at = "records.roster.preview", text = L["The member you picked, with buttons to whisper or invite."] },
  },
})

Help:Add("records.census", {
  title = L["Census"],
  purpose = L["The guild in numbers: classes, levels and professions."],
  can = {
    L["See what the guild has many or few of."],
    L["Compare classes, levels and last seen."],
    L["Post a recruiting message for what a raid lacks."],
  },
  tips = { L["Roles are counted at level 60 only."] },
  waits = L["this page fills when the guild roster has been read."],
  steps = {
    { at = "records.census.tiles", text = L["The guild at a glance: members, online, level 60 and new faces."] },
    { at = "records.census.classes", text = L["One bar for each class, in the class color."] },
    { at = "records.census.levels", text = L["How many members are in each band of ten levels."] },
    { at = "records.census.roles", text = L["Tanks, healers and damage dealers, and a recruiting message."] },
  },
})

Help:Add("records.history", {
  title = L["History"],
  purpose = L["What happened to each member: joined, promoted or left."],
  can = {
    L["Look up a member by name."],
    L["See the date of each change."],
    L["Check how many joined and left lately."],
  },
  tips = { L["Hearthsquare writes a line when it notices a change, so older changes may be missing."] },
  waits = L["this page fills when Hearthsquare notices changes to the roster."],
  steps = {
    { at = "records.history.tiles", text = L["Members now, and how many joined and left in 30 days."] },
    { at = "records.history.search", text = L["Type a name to find that member's changes."] },
    { at = "records.history.list", text = L["One line for each change, with its date."] },
  },
})

---------------------------------------------------------------------------
-- Town Hall
---------------------------------------------------------------------------
Help:Add("townhall.news", {
  title = L["News"],
  purpose = L["Posts from the officers for the whole guild."],
  can = {
    L["Read the guild's posts."],
    L["See which post is pinned or new."],
    L["Write a post, if you are an officer."],
  },
  tips = { L["A pinned post stays on top."] },
  needs = L["Officers only: writing, editing and deleting posts."],
  waits = L["this page fills when an officer writes a post."],
  steps = {
    { at = "townhall.news.list", text = L["Pick a post. New and pinned posts are marked."] },
    { at = "townhall.news.reader", text = L["The post you picked, in full."] },
    { at = "townhall.news.new", text = L["Write a post for everyone."] },
  },
})

Help:Add("townhall.week", {
  title = L["This week"],
  purpose = L["The guild's last seven days: kills, loot, new members, top contributors and what is coming."],
  can = {
    L["See the bosses killed and the loot handed out."],
    L["See who joined, who left and who did the most."],
    L["Step back up to eight weeks."],
  },
  tips = { L["New members and who left come from the roster this computer has seen."] },
  needs = L["Officers who post news or manage events can post the summary to guild chat."],
  waits = L["this page fills as the guild raids, hands out loot and grows."],
  steps = {
    { at = "townhall.week.step", text = L["Go a week back or forward."] },
    { at = "townhall.week.tiles", text = L["The week in numbers."] },
    { at = "townhall.week.kills", text = L["Each boss killed, with its raid and day."] },
    { at = "townhall.week.loot", text = L["Each item awarded and who got it. Point at a name for the member card."] },
    { at = "townhall.week.top", text = L["The most raids, kills and Crowns of the week."] },
    { at = "townhall.week.coming", text = L["The next events and how many signed up."] },
    { at = "townhall.week.post", text = L["Shows the lines first, then posts them to guild chat."] },
  },
})

Help:Add("townhall.info", {
  title = L["Guild info"],
  purpose = L["The message of the day, the guild's rules and the guild family."],
  can = {
    L["Read the message of the day."],
    L["Read the guild information."],
    L["Join or leave a guild family."],
  },
  tips = { L["A guild family is for guilds that play together. Skip it if you have one guild."] },
  needs = L["Officers edit the message and the information. The Guild Master sets up the family."],
  waits = L["this page fills when the guild has a message and information."],
  steps = {
    { at = "townhall.info.motd", text = L["The message everyone sees when they log in."] },
    { at = "townhall.info.guild", text = L["The guild information, as the game keeps it. Web addresses get a box to copy them from."] },
    { at = "townhall.info.good", text = L["Raid days, the loot rule and which officers are online."] },
    { at = "townhall.info.family", text = L["Guilds that share a code share chat and events."] },
  },
})

Help:Add("townhall.timeline", {
  title = L["Timeline"],
  purpose = L["The guild's story: joins, first kills and milestones."],
  can = {
    L["Scroll through the months."],
    L["See the guild's first kills."],
    L["See who reached a level."],
  },
  tips = {
    L["The tiles count the last 30 days."],
    L["Milestones your Hearthsquare saw are listed too: Wishlist items, professions at the top, rare recipes, titles and promotions."],
  },
  waits = L["this page fills as the guild's story happens."],
  steps = {
    { at = "townhall.timeline.tiles", text = L["Members now, who joined and left, and first kills."] },
    { at = "townhall.timeline.list", text = L["One line for each moment, with its date."] },
  },
})

Help:Add("townhall.log", {
  title = L["Guild log"],
  purpose = L["The game's own guild log, easier to read and search."],
  can = {
    L["Search by name or word."],
    L["See invites, promotions and leaves."],
    L["Load the newest lines with Refresh."],
  },
  tips = { L["The game gives out the log only when you ask, so press Refresh first."] },
  waits = L["this page fills when you press Refresh."],
  steps = {
    { at = "townhall.log.search", text = L["Type a name or a word."] },
    { at = "townhall.log.refresh", text = L["Asks the game for the guild log."] },
    { at = "townhall.log.list", text = L["Every line the game logged. Click a group to open its lines."] },
  },
})

Help:Add("townhall.ranks", {
  title = L["Ranks"],
  purpose = L["The guild's ranks and how many people hold each."],
  can = {
    L["See your own rank."],
    L["See what each rank may do."],
    L["Change rights, if you are the Guild Master."],
  },
  tips = { L["Point at a rank card to read its whole list of rights."] },
  needs = L["Guild Master only: changing rights."],
  waits = L["this page fills when the guild's ranks have been read."],
  steps = {
    { at = "townhall.ranks.tiles", text = L["Members, ranks, and how many ranks have officer rights."] },
    { at = "townhall.ranks.cards", text = L["One card for each rank, with its members and rights."] },
    { at = "townhall.ranks.change", text = L["Opens the page where each rank gets its rights."] },
  },
})

Help:Add("townhall.town", {
  title = L["Town"],
  purpose = L["Choose the town that is your guild's home."],
  can = {
    L["Look at each town."],
    L["Read what makes each town special."],
    L["Make a town ours, if you are an officer."],
  },
  tips = { L["Everyone's Town Square will show the town you choose."] },
  needs = L["Officers only: choosing the guild's town."],
  steps = {
    { at = "townhall.town.list", text = L["Pick a town to look at it."] },
    { at = "townhall.town.preview", text = L["The town you picked, larger, with its landmarks and who is there."] },
    { at = "townhall.town.set", text = L["Makes this town the guild's home."] },
  },
})

---------------------------------------------------------------------------
-- Officers' Quarters
---------------------------------------------------------------------------
Help:Add("officers.dash", {
  title = L["To do"],
  purpose = L["Everything that waits for an officer, in one place."],
  can = {
    L["Answer bank requests and store orders."],
    L["Settle loot disputes and decide trials."],
    L["See which members went quiet."],
  },
  tips = { L["Cards with nothing waiting share one line, so the busy ones stay on top."] },
  needs = L["Officers only: this hall opens for officer ranks."],
  waits = L["this page fills when a member asks for something that needs an officer."],
  steps = {
    { at = "officers.dash.tiles", text = L["How many things wait, one tile for each kind of job."] },
    { at = "officers.dash.cards", text = L["Each card is one kind of job. Empty ones share a single card."] },
    { at = "officers.dash.bank", text = L["Pick a row, then use the buttons. Here you give or decline a request."] },
  },
})

Help:Add("officers.trials", {
  title = L["Trials"],
  purpose = L["New members on trial and how they are doing."],
  can = {
    L["Start a trial for a member."],
    L["See when each trial ends."],
    L["Mark a trial as passed, not passed, or give it one more week."],
  },
  tips = { L["Trials that are over also show on the To do tab."] },
  needs = L["Officers only: starting and ending trials."],
  waits = L["this page fills when an officer starts a trial."],
  steps = {
    { at = "officers.trials.tiles", text = L["How many are on trial, to decide, passed and ended."] },
    { at = "officers.trials.list", text = L["Pick a trial to see its details."] },
    { at = "officers.trials.details", text = L["Attendance, loot and kudos so far, and the sponsor's note. Passed, Did not pass or Extend one week. Did not pass asks first."] },
    { at = "officers.trials.start", text = L["Type a name, pick the length and start a new trial."] },
  },
})

Help:Add("officers.actions", {
  title = L["Actions"],
  purpose = L["Do one thing to many members at once."],
  can = {
    L["Promote, demote or remove several members."],
    L["Preview who is affected before you act."],
    L["Invite someone to the guild or your group."],
  },
  tips = { L["Nothing changes until you click Do it. Everything done here is recorded."] },
  needs = L["Officers only: your rank must be allowed to promote, demote or remove."],
  waits = L["this page fills when officers have done something here."],
  steps = {
    { at = "officers.actions.names", text = L["Pick the members to act on."] },
    { at = "officers.actions.action", text = L["Pick what to do, then Preview to see who is affected."] },
    { at = "officers.actions.invite", text = L["Fills the chat box with an invite. You press Enter."] },
    { at = "officers.actions.recent", text = L["Everything done here is recorded."] },
  },
})

---------------------------------------------------------------------------
-- Ranks and Rights
---------------------------------------------------------------------------
Help:Add("rights", {
  title = L["Ranks & Rights"],
  purpose = L["Which rank may do what in Hearthsquare."],
  can = {
    L["Tick a right for a rank."],
    L["See which ranks have any rights."],
    L["Read what each right means by pointing at it."],
  },
  tips = { L["Nothing counts until you press Save rights. The Guild Master always has every right."] },
  needs = L["Guild Master only: changing rights."],
  steps = {
    { at = "rights.tiles", text = L["How many ranks and rights there are, and what the lowest rank may do."] },
    { at = "rights.head", text = L["One column for each rank."] },
    { at = "rights.grid", text = L["One row for each right. Tick a box to let that rank do it."] },
    { at = "rights.save", text = L["Saves the setup and shares it with every member."] },
  },
})

---------------------------------------------------------------------------
-- War Room: Raid night, Raid teams, Attendance
---------------------------------------------------------------------------
Help:Add("warroom.raid", {
  title = L["Raid night"],
  purpose = L["Run a raid night: who is here, which bosses fell and the Warmarks to hand out."],
  can = {
    L["Start and stop the raid record."],
    L["Put players on standby."],
    L["Award the night's Warmarks."],
  },
  tips = { L["Only one person needs to start the record. Everyone else gets it."] },
  needs = L["Officers and raid leaders: recording a raid and awarding Warmarks."],
  waits = L["this page fills when a raid is recorded."],
  steps = {
    { at = "raid.team", text = L["Pick the raid team you are running."] },
    { at = "raid.start", text = L["Starts the record: who is here, bosses killed and standby."] },
    { at = "raid.tiles", text = L["The raid, attendance checks, bosses down and who is on standby."] },
    { at = "raid.pay", text = L["What each raider earned, waiting to be awarded."] },
    { at = "raid.award", text = L["Records the Warmarks earned. It needs the right to edit Warmarks."] },
  },
})

Help:Add("warroom.teams", {
  title = L["Raid teams"],
  purpose = L["Fixed groups of raiders with their own leaders and loot rules."],
  can = {
    L["Make a raid team."],
    L["Pick its members and its raid leaders."],
    L["Choose the loot rules it plays by."],
  },
  tips = { L["A team with no members picked includes everyone in the guild."] },
  needs = L["Officers only: making and changing teams."],
  waits = L["this page fills when an officer makes a team."],
  steps = {
    { at = "teams.list", text = L["Your teams. Pick one to change it."] },
    { at = "teams.new", text = L["Starts a new team."] },
    { at = "teams.edit", text = L["The team's name, members and raid leaders."] },
    { at = "teams.loot", text = L["The loot rules this team plays by."] },
    { at = "teams.save", text = L["Saves the team."] },
    { at = "teams.roles", text = L["Sets the role each member raids in."] },
  },
})

Help:Add("warroom.attendance", {
  title = L["Attendance"],
  purpose = L["Who came to the last raids and which bosses fell."],
  can = {
    L["See each raider's share of the raids."],
    L["See which bosses are down."],
    L["Switch to another raid team."],
  },
  tips = { L["Players on standby count as present."] },
  waits = L["this page fills when a raid has been recorded."],
  steps = {
    { at = "attendance.team", text = L["Pick the raid team to look at."] },
    { at = "attendance.tiles", text = L["Raids held, average attendance and bosses defeated."] },
    { at = "attendance.list", text = L["Each raider and the share of raids they came to."] },
    { at = "attendance.boss", text = L["The bosses this team has defeated."] },
  },
})

Help:Add("warroom.readiness", {
  title = L["Readiness"],
  purpose = L["One look before a raid: who signed up, their gear, their supplies and who is not ready."],
  can = {
    L["Pick an upcoming event."],
    L["See what each raider is missing."],
    L["Post who is not ready to raid chat."],
  },
  tips = {
    L["Point at a verdict to see the slots without an enchant, weak enchants and what is missing."],
    L["Members who keep their gear or supplies private show No data."],
  },
  needs = L["Raid leaders and officers: posting to chat."],
  waits = L["this page fills when raiders sign up for an event."],
  steps = {
    { at = "readiness.event", text = L["Pick the event to check."] },
    { at = "readiness.tiles", text = L["How many signed up, and how many are ready."] },
    { at = "readiness.list", text = L["Each raider, not ready first, with item level, enchants, Be Prepared and attendance."] },
    { at = "readiness.post", text = L["Posts the names and what they miss to raid chat, or guild chat outside a raid."] },
  },
})

---------------------------------------------------------------------------
-- War Room: Be Prepared
---------------------------------------------------------------------------
Help:Add("warroom.prepared.bosses", {
  title = L["Bosses"],
  purpose = L["Extra items for single bosses, like a fire protection potion for Onyxia."],
  can = {
    L["Pick a raid and a boss."],
    L["See what that boss asks for."],
    L["Add a line of your own."],
  },
  tips = { L["Your own list is yours alone. The guild's preset is for every raider."] },
  needs = L["Officers and Consumable Managers: changing the guild's preset."],
  waits = L["this page fills when a raid is known."],
  steps = {
    { at = "prep.bosses.raid", text = L["Pick the dungeon or raid."] },
    { at = "prep.bosses.boss", text = L["Pick a boss, or every boss."] },
    { at = "prep.bosses.mode", text = L["Whose list you are changing: yours or, as a manager, the guild's."] },
    { at = "prep.bosses.list", text = L["What the picked boss asks for."] },
    { at = "prep.bosses.form", text = L["Add a line of your own or change a count."] },
  },
})

Help:Add("warroom.prepared.shopping", {
  title = L["Shopping"],
  purpose = L["Everything you still need to buy or make before the next raid."],
  can = {
    L["See what is missing, line by line."],
    L["See the materials for all of it together."],
    L["Find a guildmate who can craft it."],
  },
  tips = { L["Pick a raid to shop for it. My list only shows just your own lines."] },
  waits = L["this page fills when something on your list is missing."],
  steps = {
    { at = "prep.shop.raid", text = L["Pick what you are shopping for."] },
    { at = "prep.shop.window", text = L["Opens your shopping list as a small window that stays up while you shop."] },
    { at = "prep.shop.list", text = L["Each line is one item with what it takes to make."] },
    { at = "prep.shop.detail", text = L["Pick a line to see who in the guild can craft it."] },
    { at = "prep.shop.order", text = L["Posts an order for any crafter to take."] },
    { at = "prep.shop.want", text = L["Change how many you want, or take the line off your list."] },
  },
})

Help:Add("warroom.prepared.guild", {
  title = L["Guild list"],
  purpose = L["What the guild asks every raider to bring."],
  can = {
    L["Read the guild's list for each class and role."],
    L["Add, remove or swap a line, if you manage it."],
    L["See who manages the guild's lists."],
  },
  tips = { L["Pick a class and a role to see the list for that raider."] },
  needs = L["Officers and Consumable Managers: changing the guild's list."],
  waits = L["this page fills when the guild has a list."],
  steps = {
    { at = "prep.guild.class", text = L["Pick a class, or Everyone."] },
    { at = "prep.guild.list", text = L["The guild's list for that class and role."] },
    { at = "prep.guild.form", text = L["Add a line or change a count."] },
    { at = "prep.guild.managers", text = L["Switch to the members who may edit these lists."] },
  },
})

Help:Add("warroom.prepared.enchants", {
  title = L["Enchants"],
  purpose = L["How good the enchants on your gear are, in your guild's own judgment."],
  can = {
    L["See which of your enchants are best, acceptable, weak or missing."],
    L["Read what the guild rates as better for a slot."],
    L["Sort enchants into tiers and require slots, if you manage the lists."],
  },
  tips = {
    L["The addon learns enchants from the gear guildmates share. Nothing is typed in."],
    L["An enchant nobody has rated counts as enchanted, nothing more."],
  },
  needs = L["Officers and Consumable Managers: rating enchants and requiring slots."],
  waits = L["this page fills when your guild rates its first enchant."],
  steps = {
    { at = "prep.ench.tiles", text = L["How many slots are enchanted, how many enchants are weak and how many are missing."] },
    { at = "prep.ench.list", text = L["Each slot with its enchant and the guild's verdict."] },
    { at = "prep.ench.better", text = L["Pick a slot to read what the guild rates as best for it."] },
    { at = "prep.ench.rate", text = L["Those who manage the guild's lists rate the enchants here."] },
  },
})

Help:Add("warroom.prepared.record", {
  title = L["My record"],
  purpose = L["Your own history: how prepared you were, night by night."],
  can = {
    L["See your streak."],
    L["Switch the reminders on or off."],
    L["Choose who else may see your record."],
  },
  tips = { L["Everyone sees your streak. Officers and Consumable Managers also see what you missed."] },
  waits = L["this page fills after your first recorded raid night."],
  steps = {
    { at = "prep.record.tiles", text = L["Your streak now, your best streak and your raid nights."] },
    { at = "prep.record.list", text = L["Your raid nights, one line each."] },
    { at = "prep.record.side", text = L["The three reminders and who else may see your record."] },
    { at = "prep.record.preview", text = L["Shows what the reminder looks like."] },
  },
})

Help:Add("warroom.prepared.board", {
  title = L["Most prepared"],
  purpose = L["The guild's longest streaks of coming fully ready."],
  can = {
    L["See the board."],
    L["See your own place."],
    L["Read how streaks work."],
  },
  tips = { L["Only Required items can end a streak."] },
  waits = L["this page fills after the first recorded raid night."],
  steps = {
    { at = "prep.board.tiles", text = L["The longest streak now, the best ever and your place."] },
    { at = "prep.board.list", text = L["Everyone's streak, longest first."] },
    { at = "prep.board.how", text = L["How a night counts toward a streak."] },
  },
})

Help:Add("warroom.prepared.summary", {
  title = L["Summary"],
  purpose = L["For officers: how prepared the raid was on a night."],
  can = {
    L["Pick a night, or the raid right now."],
    L["See who was short."],
    L["See it boss by boss."],
  },
  tips = { L["Raiders short three raids in a row get a card of their own."] },
  needs = L["Officers and Consumable Managers only."],
  waits = L["this page fills when a raid night is on record."],
  steps = {
    { at = "prep.summary.tiles", text = L["How many raiders are covered, short or unknown."] },
    { at = "prep.summary.night", text = L["Pick the raid right now or a recorded night."] },
    { at = "prep.summary.list", text = L["Each raider and whether they were ready."] },
    { at = "prep.summary.boss", text = L["The same night, boss by boss."] },
  },
})

Help:Add("warroom.prepared.desk", {
  title = L["Supplies"],
  purpose = L["For managers: what the guild hands out and to whom."],
  can = {
    L["Plan who gets which supplies."],
    L["See what is owed tonight."],
    L["Watch the guild's stock."],
  },
  tips = { L["Show stock switches between the plan and the stock."] },
  needs = L["Consumable Managers only."],
  waits = L["this page fills when the supply plan has lines."],
  steps = {
    { at = "prep.desk.tiles", text = L["Members supplied, items owed tonight, low stock and nights covered."] },
    { at = "prep.desk.list", text = L["The supply plan, or the stock when you switch."] },
    { at = "prep.desk.swap", text = L["Switches between the plan and the stock."] },
    { at = "prep.desk.form", text = L["Add a line or change one."] },
  },
})

---------------------------------------------------------------------------
-- Loot Office
---------------------------------------------------------------------------
Help:Add("loot.mine", {
  title = L["My loot"],
  purpose = L["Your Warmarks, your reserves and the loot you won."],
  can = {
    L["See your Warmarks and your place in line."],
    L["Reserve an item when a reserve sheet is open."],
    L["Open the Loot Atlas."],
  },
  tips = { L["Point at the Your Warmarks tile to see every team's Warmarks."] },
  waits = L["this page fills when your guild has raided and gives out loot."],
  steps = {
    { at = "loot.mine.tiles", text = L["Your Warmarks, reserves used, items won and your place in line."] },
    { at = "loot.mine.reserves", text = L["Your reserves for the loot master's sheet. Add or cancel them here."] },
    { at = "loot.mine.atlas", text = L["Browse every dungeon and raid for items."] },
    { at = "loot.mine.won", text = L["Everything you won, newest first."] },
  },
})

Help:Add("loot.how", {
  title = L["How it works"],
  purpose = L["The guild's loot rules in plain words."],
  can = {
    L["Read how Warmarks are earned and spent."],
    L["Read who wins an item and why."],
    L["See the latest awards."],
  },
  tips = { L["The tiles show your own numbers under these rules."] },
  steps = {
    { at = "loot.how.tiles", text = L["Your Warmarks, your place, what a raid pays and what a chest piece costs."] },
    { at = "loot.how.rules", text = L["The rules in plain words. Scroll to read them all."] },
    { at = "loot.how.recent", text = L["The latest items given out."] },
    { at = "loot.how.practice", text = L["Opens a practice round: the loot pop-up with a pretend item. Nothing in it is real."] },
  },
})

Help:Add("loot.master", {
  title = L["Loot master"],
  purpose = L["Set up and run the loot of a raid."],
  can = {
    L["Press Raid loot to choose the rules and run every drop from one window."],
    L["Open a reserve sheet for the raid."],
    L["Add hard reserves and priority lists."],
  },
  tips = {
    L["Lock the sheet before the pull so nobody changes a reserve."],
    L["Type /hsq raidloot to open Raid loot, and /hsq lootlog to see who got what."],
    L["Loot council: tick who votes, raiders roll to show they want it, and the votes decide. /hsq council opens the table again."],
    L["Hard reserves keep an item for the guild, the raid team or players you pick. Only their rolls count."],
  },
  needs = L["Officers and the team's raid leaders only."],
  waits = L["this page fills when a reserve sheet or a loot session is open."],
  steps = {
    { at = "loot.master.team", text = L["Pick the raid team whose loot you run."] },
    { at = "loot.master.tiles", text = L["Reserves, hard reserves, items waiting and items to hand out."] },
    { at = "loot.master.sheet", text = L["Open, lock or close the reserve sheet, and see the reserves."] },
    { at = "loot.master.session", text = L["Where a loot session is started and watched."] },
    { at = "loot.master.start", text = L["Starts the session. Boss loot is added for you."] },
    { at = "loot.master.timer", text = L["How long raiders have to answer each item. No timer means they can answer until you award it."] },
    { at = "loot.master.practice", text = L["Opens the session window with pretend items and raiders, to try its controls. Nothing in it is real."] },
  },
})

Help:Add("loot.charter", {
  title = L["Loot Charter"],
  purpose = L["The rules the guild agreed on for handing out loot."],
  can = {
    L["Read the rules in the order they apply."],
    L["Pick a ready-made set of rules for a team."],
    L["Name your rules, change any rule, add and remove rules and put them in your order."],
  },
  tips = {
    L["The first rule that matches an item decides how it is handed out."],
    L["While customizing, click a rule to change it in the boxes under the list."],
  },
  needs = L["Officers only: changing the rules."],
  steps = {
    { at = "loot.charter.team", text = L["Pick the raid team."] },
    { at = "loot.charter.bundle", text = L["Look through the ready-made sets of rules."] },
    { at = "loot.charter.use", text = L["Gives the shown rules to the team."] },
    { at = "loot.charter.custom", text = L["Make your own version of the rules."] },
    { at = "loot.charter.rules", text = L["The rules, top to bottom. The first match wins."] },
  },
})

Help:Add("loot.warmarks", {
  title = L["Warmarks"],
  purpose = L["Everyone's Warmarks: earned, spent and priority."],
  can = {
    L["See the standings of a raid team."],
    L["Find your own place in line."],
    L["Correct an amount with a reason, if you are an officer."],
  },
  tips = { L["Every correction is shown in the history with its reason."] },
  needs = L["Officers only: the officer tools."],
  waits = L["this page fills when your raid team has earned Warmarks."],
  steps = {
    { at = "loot.warmarks.team", text = L["Pick the raid team."] },
    { at = "loot.warmarks.table", text = L["Each player's Warmarks, what they earned, spent and their priority."] },
    { at = "loot.warmarks.tools", text = L["Adjust a player's Warmarks and set how the system works."] },
  },
})

Help:Add("loot.history", {
  title = L["History"],
  purpose = L["Every item from your raids: who got it, from which boss, when and why."],
  can = {
    L["Search by player, item, boss or raid."],
    L["Click a raid night to open or close it."],
    L["Dispute an award that looks wrong."],
  },
  tips = { L["A dispute goes to the officers with the item and the player."] },
  waits = L["this page fills when loot has been given out."],
  steps = {
    { at = "loot.history.search", text = L["Type a player, an item, a boss or a raid."] },
    { at = "loot.history.list", text = L["Raid nights, their bosses, and who got what. Items you saw in other people's raids are only on your PC."] },
    { at = "loot.history.dispute", text = L["Click an award of the guild to pick it, then tell the officers what went wrong."] },
    { at = "loot.history.export", text = L["Copy the history out as text."] },
  },
})

---------------------------------------------------------------------------
-- Barracks
---------------------------------------------------------------------------
Help:Add("barracks.bounty", {
  title = L["Bounty Board"],
  purpose = L["Players to watch out for, kept on your own list and on the guild's."],
  can = {
    L["List a player with the reason."],
    L["Get a warning when a listed player joins you or whispers you."],
    L["Import a list you already keep."],
  },
  tips = { L["My list is private to you. The guild list is shared and kept by officers."] },
  waits = L["this page fills when a player is listed."],
  steps = {
    { at = "barracks.bounty.tiles", text = L["How many players are listed, and for what."] },
    { at = "barracks.bounty.list", text = L["Everyone listed. Click one to read more."] },
    { at = "barracks.bounty.search", text = L["Find a player by name."] },
    { at = "barracks.bounty.details", text = L["The reason, who added the player and when."] },
    { at = "barracks.bounty.form", text = L["List a new player, or paste a whole list."] },
  },
})

Help:Add("barracks.pvp", {
  title = L["PvP"],
  purpose = L["The guild's honorable kills, ranked."],
  can = {
    L["See who has the most honorable kills."],
    L["Find your own rank."],
    L["Plan a battleground night in the War Room."],
  },
  tips = { L["Members who keep their statistics private are not listed."] },
  waits = L["this page fills when guildmates share their PvP statistics."],
  steps = {
    { at = "barracks.pvp.tiles", text = L["Guild kills, your rank, your kills and how many are ranked."] },
    { at = "barracks.pvp.list", text = L["The ranking, most kills first."] },
    { at = "barracks.pvp.night", text = L["Opens the War Room to set up a battleground night."] },
    { at = "barracks.pvp.about", text = L["Where these numbers come from, and whether yours are in."] },
  },
})

Help:Add("barracks.contracts", {
  title = L["Contracts"],
  purpose = L["Ask guildmates for help and offer Crowns, or take a request yourself."],
  can = {
    L["Post a request with Crowns on offer."],
    L["Take a request and help out."],
    L["Confirm a job is done so the helpers get paid."],
  },
  tips = {
    L["Confirm while you are still grouped. Hearthsquare notes that you were together."],
    L["A bounty can be as much again as the guild pays for that kind of help. If nobody takes the request in 30 days, the bounty goes back to you."],
    L["Officers can decline a finished request instead of paying it. Nobody is paid then and the bounty goes back."],
  },
  needs = L["Officers only: paying the helpers."],
  waits = L["this page fills when someone posts a request."],
  steps = {
    { at = "barracks.contracts.tiles", text = L["Open requests, yours, Crowns on offer and jobs done this week."] },
    { at = "barracks.contracts.list", text = L["All requests. Filter by kind or state."] },
    { at = "barracks.contracts.details", text = L["Who posted it, the reward, the helpers and the status."] },
    { at = "barracks.contracts.take", text = L["Offer your help with this request."] },
    { at = "barracks.contracts.form", text = L["Post what you need help with and the Crowns you offer."] },
  },
})

---------------------------------------------------------------------------
-- Treasury
---------------------------------------------------------------------------
Help:Add("treasury.overview", {
  title = L["Overview"],
  purpose = L["The guild bank at a glance."],
  can = {
    L["See the gold in the bank and how it changed."],
    L["See who gave and who took."],
    L["Check how many Crowns you have."],
  },
  tips = { L["The givers list fills after someone opens the bank's money log in the game."] },
  waits = L["this page fills when someone has opened the guild bank."],
  steps = {
    { at = "treasury.overview.tiles", text = L["Gold in the bank, the change in 7 days, what the items are worth and your Crowns."] },
    { at = "treasury.overview.chart", text = L["The bank's gold over time."] },
    { at = "treasury.overview.givers", text = L["Who put money in and who took it out."] },
  },
})

Help:Add("treasury.contents", {
  title = L["Contents"],
  purpose = L["What is in the guild bank, and a way to ask for it."],
  can = {
    L["Search the bank for an item."],
    L["Click an item to pick it."],
    L["Ask the officers for an item."],
  },
  tips = {
    L["The list fills after someone has opened the guild bank in the game."],
    L["The Guild Master chooses which bank tabs are shared with the guild (the Shared tabs button)."],
  },
  waits = L["this page fills when someone has opened the guild bank."],
  steps = {
    { at = "treasury.contents.search", text = L["Type what you look for."] },
    { at = "treasury.contents.list", text = L["What the bank holds. Click an item to pick it."] },
    { at = "treasury.contents.ask", text = L["The picked item, and how many you want."] },
    { at = "treasury.contents.request", text = L["Sends your request to the officers."] },
  },
})

Help:Add("treasury.requests", {
  title = L["Requests"],
  purpose = L["Items guildmates asked for from the bank."],
  can = {
    L["See every request and its state."],
    L["Ask for an item through the Contents tab."],
    L["Mark a request as given or decline it."],
  },
  tips = { L["Ask for items from the Contents tab."] },
  needs = L["Answering needs the right to run the guild store."],
  waits = L["this page fills when someone asks for an item."],
  steps = {
    { at = "treasury.requests.list", text = L["All requests. Click one to read it."] },
    { at = "treasury.requests.ask", text = L["Goes to Contents, where you pick an item."] },
    { at = "treasury.requests.details", text = L["Who asked, for what, and what happened."] },
    { at = "treasury.requests.give", text = L["Marks the picked request as given."] },
  },
})

Help:Add("treasury.crowns", {
  title = L["Crowns"],
  purpose = L["The guild's own coin: how you earn it and what you have."],
  can = {
    L["See how you earn Crowns."],
    L["See who earned lately and the standings."],
    L["Give Crowns for a good reason."],
  },
  tips = {
    L["Point at a tile to see what it counts."],
    L["Awards by hand give one member at most 100 Crowns a week. The caps for deposit Crowns are one per player: alts count with their main."],
  },
  needs = L["Giving Crowns needs the right to run the guild store."],
  waits = L["this page fills when Crowns have been earned."],
  steps = {
    { at = "treasury.crowns.tiles", text = L["Your Crowns, what is free to spend, and this week's earning and spending."] },
    { at = "treasury.crowns.earn", text = L["Each way to earn Crowns and what it pays."] },
    { at = "treasury.crowns.side", text = L["Recent earning, the standings, or the officers' tools."] },
    { at = "treasury.crowns.view", text = L["Switch what this card shows."] },
    { at = "treasury.crowns.give", text = L["Reward a member for an activity. The guild's list sets the amount."] },
  },
})

Help:Add("treasury.store", {
  title = L["Store"],
  purpose = L["Spend Crowns on rewards the guild offers."],
  can = {
    L["Browse the rewards."],
    L["Buy a reward with your Crowns."],
    L["Add or change rewards."],
  },
  tips = {
    L["Your orders shows what you bought and what is still waiting."],
    L["A reward's limit per person is one per player: alts count with their main."],
  },
  needs = L["Adding rewards and filling orders needs the right to run the guild store."],
  waits = L["this page fills when the guild adds rewards to the store."],
  steps = {
    { at = "treasury.store.list", text = L["Every reward and its price."] },
    { at = "treasury.store.details", text = L["The picked reward and what it gives."] },
    { at = "treasury.store.buy", text = L["Spends your Crowns on the picked reward."] },
    { at = "treasury.store.orders", text = L["What you bought, and what still waits to be handed over."] },
    { at = "treasury.store.add", text = L["Add a new reward to the store."] },
  },
})

Help:Add("treasury.flowers", {
  title = L["Flowers"],
  purpose = L["Who supplied the guild, what you received from it, and a way to say thanks."],
  can = {
    L["See who supplied each kind of item, and how much."],
    L["Say thanks for what the guild handed you."],
    L["Correct the list and send the raid-night alert."],
  },
  tips = {
    L["The list comes from the guild bank's log. Open the bank now and then so the log is read."],
    L["Switch off Name me when I supply the guild under Settings, Privacy to give as a guildmate."],
  },
  needs = L["Correcting the list needs the right to run the guild store."],
  waits = L["this page fills when somebody opens the guild bank after items were put in."],
  steps = {
    { at = "treasury.flowers.tiles", text = L["Your thanks, what you supplied, how many gave, and what was handed to you."] },
    { at = "treasury.flowers.list", text = L["Each kind of item and who supplied it. Gold has its own line. Click a line for its givers."] },
    { at = "treasury.flowers.view", text = L["Switch between what was received and who gave it. Officers also find their tools here."] },
    { at = "treasury.flowers.side", text = L["What the guild handed you and who it came from. Officers see every member's."] },
    { at = "treasury.flowers.thanks", text = L["One click thanks every giver of the picked hand-out. Each hand-out can be thanked once."] },
  },
})

Help:Add("treasury.economy", {
  title = L["Economy"],
  purpose = L["How Crowns are earned and spent in the guild."],
  can = {
    L["See how many Crowns were given out and spent."],
    L["Read the earning rules."],
    L["Change the automatic earning."],
  },
  tips = {
    L["A warning here means too many Crowns are given out compared with what is spent."],
    L["One activity pays at most 50 Crowns, whatever number is set."],
  },
  needs = L["Officers only: this page shows for those who run the guild store."],
  waits = L["this page fills when Crowns have been given out."],
  steps = {
    { at = "treasury.economy.tiles", text = L["Crowns given out, spent, in circulation and the typical balance."] },
    { at = "treasury.economy.rules", text = L["What each activity pays. The Guild Master clicks a line to change it."] },
    { at = "treasury.economy.change", text = L["Change what is paid automatically."] },
    { at = "treasury.economy.health", text = L["What was spent against what was given out."] },
    { at = "treasury.economy.bought", text = L["The rewards members bought lately."] },
  },
})

---------------------------------------------------------------------------
-- Artisan's Row
---------------------------------------------------------------------------
Help:Add("artisans.who", {
  title = L["Find a crafter"],
  purpose = L["Who in the guild can make an item."],
  can = {
    L["Search for an item or a recipe."],
    L["See who knows it and who is online."],
    L["Whisper a crafter or ask for the item."],
  },
  tips = { L["Open each of your profession windows once, so others can find you."] },
  waits = L["this page fills when guildmates share their professions."],
  steps = {
    { at = "artisans.who.search", text = L["Type part of an item or recipe name."] },
    { at = "artisans.who.professions", text = L["Pick a profession to see who has it."] },
    { at = "artisans.who.crafters", text = L["Everyone who has the picked profession."] },
    { at = "artisans.who.answers", text = L["Recipes that match your search, and who can craft them."] },
    { at = "artisans.who.whisper", text = L["Whisper the picked crafter."] },
  },
})

Help:Add("artisans.orders", {
  title = L["Crafting orders"],
  purpose = L["Ask the guild to craft something, or craft for others."],
  can = {
    L["Post an order for a guildmate to craft."],
    L["Take an order you can craft."],
    L["Confirm that you got the item."],
  },
  tips = { L["An officer pays the crafter in Crowns once you confirm."] },
  waits = L["this page fills when someone posts an order."],
  steps = {
    { at = "artisans.orders.tiles", text = L["Open orders, the ones you craft, your own and your Crowns."] },
    { at = "artisans.orders.list", text = L["All orders. Click one to read it."] },
    { at = "artisans.orders.details", text = L["Who asked, for what, and who is crafting it."] },
    { at = "artisans.orders.take", text = L["Tell them you will craft it."] },
    { at = "artisans.orders.form", text = L["Post the item you want and what you offer."] },
  },
})

Help:Add("artisans.upgrades", {
  title = L["Upgrades for me"],
  purpose = L["What guild crafters could make that is better than what you wear."],
  can = {
    L["See crafted upgrades for your gear."],
    L["See who can make each one."],
    L["Turn an upgrade into a crafting order."],
  },
  tips = { L["Only crafters who share their professions are counted."] },
  waits = L["this page fills when guildmates share their professions."],
  steps = {
    { at = "artisans.upgrades.tiles", text = L["Upgrades found, the biggest gain and crafters online."] },
    { at = "artisans.upgrades.list", text = L["Each upgrade and how much better it is."] },
    { at = "artisans.upgrades.order", text = L["Turns the picked upgrade into an order."] },
  },
})

Help:Add("artisans.cooldowns", {
  title = L["Cooldowns"],
  purpose = L["Whose long profession cooldowns are ready."],
  can = {
    L["See who has a cooldown ready."],
    L["See what will be ready today."],
    L["Ask a crafter for it or whisper them."],
  },
  tips = { L["Transmutes and other long cooldowns show here when crafters share them."] },
  waits = L["this page fills when crafters share their cooldowns."],
  steps = {
    { at = "artisans.cooldowns.tiles", text = L["Ready now, ready today and how many cooldowns are shared."] },
    { at = "artisans.cooldowns.list", text = L["Each cooldown, who has it and when it is ready."] },
    { at = "artisans.cooldowns.order", text = L["Turns the picked cooldown into an order."] },
  },
})

Help:Add("artisans.book", {
  title = L["Recipe book"],
  purpose = L["Every recipe of a profession: who in the guild knows it and who still needs it."],
  can = {
    L["See how many guildmates know a recipe."],
    L["See who still needs it, and who marked it as wanted."],
    L["Find the recipe scrolls you carry that a guildmate needs."],
  },
  tips = {
    L["See where a recipe comes from: press \"Where to get it\"."],
    L["Only guildmates who shared a profession's list are counted."],
    L["The same count shows in a recipe scroll's tooltip."],
  },
  waits = L["this page fills when you and your guildmates have opened your profession windows."],
  steps = {
    { at = "artisans.book.tiles", text = L["The professions and recipes in the book, and the scrolls you carry that somebody needs."] },
    { at = "artisans.book.search", text = L["Type part of a recipe name."] },
    { at = "artisans.book.professions", text = L["Pick a profession."] },
    { at = "artisans.book.recipes", text = L["Its recipes, with how many guildmates know each."] },
    { at = "artisans.book.who", text = L["Who knows the picked recipe and who still needs it."] },
  },
})

Help:Add("artisans.mine", {
  title = L["My professions"],
  purpose = L["Your professions, and every recipe of them: the ones you know and the ones you do not."],
  can = {
    L["See your professions and which cooldowns are ready."],
    L["See which recipes you do not know yet, and where to get them."],
    L["Mark a recipe you want, so guildmates who find it think of you."],
  },
  tips = {
    L["Open each profession window once so Hearthsquare remembers it."],
    L["Shift-click a source to put it into your chat."],
    L["The sources come with the Hearthsquare Loot Data add-on. Point at one to see whether players saw it in Forever."],
  },
  waits = L["this page fills when you have opened a profession window."],
  steps = {
    { at = "artisans.mine.tiles", text = L["Your professions, the recipes you know, ready cooldowns and the recipes you do not know."] },
    { at = "artisans.mine.cards", text = L["One card for each profession you share."] },
    { at = "artisans.mine.recipes", text = L["Every recipe of the picked profession, with a tick or a cross, and where to get the picked one."] },
  },
})

---------------------------------------------------------------------------
-- Adventurers' Gate
---------------------------------------------------------------------------
Help:Add("gate.plans", {
  title = L["Today"],
  purpose = L["Say what you plan to do today and find guildmates who want the same."],
  can = {
    L["Add what you plan to do today."],
    L["See guildmates whose plans fit yours."],
    L["Invite or whisper a match."],
  },
  tips = { L["Click the Groups looking or On your Wishlist tile to jump to that tab."] },
  waits = L["this page fills when guildmates add their plans."],
  steps = {
    { at = "gate.plans.tiles", text = L["Your plans, matches for you, open groups and your Wishlist."] },
    { at = "gate.plans.form", text = L["Say what you will do, where, when and as what role."] },
    { at = "gate.plans.add", text = L["Adds the plan. Guildmates see it."] },
    { at = "gate.plans.matches", text = L["Guildmates whose plans fit yours."] },
  },
})

Help:Add("gate.finder", {
  title = L["Group finder"],
  purpose = L["Groups guildmates are putting together, and the roles they need."],
  can = {
    L["See open groups and who they still need."],
    L["Ask to join a group."],
    L["Post a group of your own."],
  },
  tips = { L["Whisper the leader if you have a question before you join."] },
  waits = L["this page fills when someone posts a group."],
  steps = {
    { at = "gate.finder.tiles", text = L["Groups looking, and how many tanks, healers and damage dealers are wanted."] },
    { at = "gate.finder.board", text = L["Every open group. Click one to read it."] },
    { at = "gate.finder.details", text = L["Who leads it, what for and who asked to join."] },
    { at = "gate.finder.join", text = L["Asks the leader to take you."] },
    { at = "gate.finder.post", text = L["Post your own group and the roles you still need."] },
  },
})

Help:Add("gate.wish", {
  title = L["Wishlist"],
  purpose = L["The items you still want, and where to get them."],
  can = {
    L["Add items from the Loot Atlas."],
    L["See who wants the same items."],
    L["See the best runs for your list."],
  },
  tips = { L["Show in the Loot Atlas jumps to where an item drops."] },
  waits = L["this page fills when you add items to your Wishlist."],
  steps = {
    { at = "gate.wish.tiles", text = L["Items on your list, places to go, best runs and who wants the same."] },
    { at = "gate.wish.list", text = L["Your Wishlist. Add or remove items here."] },
    { at = "gate.wish.atlas", text = L["Pick items from the Loot Atlas."] },
    { at = "gate.wish.runs", text = L["The dungeons and raids that drop most of what you want."] },
  },
})

Help:Add("gate.lists", {
  title = L["Lists"],
  purpose = L["Wishlists the guild shares, and your own to share."],
  can = {
    L["Browse the guild's library of lists."],
    L["Use a list as your Wishlist or keep it beside it."],
    L["Publish your own Wishlist for others."],
  },
  tips = { L["Use this list replaces your Wishlist, so it asks you first."] },
  waits = L["this page fills when someone publishes a list."],
  steps = {
    { at = "gate.lists.library", text = L["Lists the guild shared. Click one to read it."] },
    { at = "gate.lists.details", text = L["The items in the picked list."] },
    { at = "gate.lists.use", text = L["Replaces your Wishlist with this list."] },
    { at = "gate.lists.share", text = L["Give your Wishlist a title and share it with the guild."] },
  },
})

---------------------------------------------------------------------------
-- Hall of Legends
---------------------------------------------------------------------------
Help:Add("heroes.legends", {
  title = L["Legends"],
  purpose = L["The guild's record holders, serious and silly, and who is close behind them."],
  can = {
    L["See who holds each title."],
    L["Look at the guild's first kills."],
    L["Spot your own titles by their star."],
  },
  tips = { L["Click a title to open its full board."] },
  waits = L["this page fills when guildmates share their statistics."],
  steps = {
    { at = "heroes.legends.tiles", text = L["The guild in four numbers."] },
    { at = "heroes.legends.period", text = L["Switch between all time and a month."] },
    { at = "heroes.legends.search", text = L["Find a title or a name."] },
    { at = "heroes.legends.refresh", text = L["Asks guildmates for numbers you do not have yet."] },
    { at = "heroes.legends.cards", text = L["The holder, the number, and who is close behind."] },
  },
})

Help:Add("heroes.boards", {
  title = L["Boards"],
  purpose = L["Pick any statistic and see the whole guild ranked by it."],
  can = {
    L["Pick a statistic from the list."],
    L["See every member ranked, best first."],
    L["Find your own place on a board."],
  },
  tips = { L["Search finds a statistic in every group at once."] },
  waits = L["this page fills when guildmates share their statistics."],
  steps = {
    { at = "heroes.boards.group", text = L["Choose a group of statistics."] },
    { at = "heroes.boards.period", text = L["Count all time or one month."] },
    { at = "heroes.boards.tiles", text = L["The guild total, the average, the leader and your place."] },
    { at = "heroes.boards.statistics", text = L["Pick a statistic. Click a name to see its board."] },
    { at = "heroes.boards.ranking", text = L["Everyone ranked. Point at a name for a card."] },
  },
})

Help:Add("heroes.dungeons", {
  title = L["Dungeons"],
  purpose = L["Who cleared which dungeon or raid, and how often."],
  can = {
    L["See how often each member cleared a place."],
    L["Pick a place to see its best members."],
    L["Open a place in the Loot Atlas."],
  },
  tips = { L["The counters start the day each member installed this version."] },
  waits = L["this page fills when guildmates clear dungeons with Hearthsquare."],
  steps = {
    { at = "heroes.dungeons.period", text = L["Count all time or one month."] },
    { at = "heroes.dungeons.grid", text = L["Members down the side, places across with a short name under each. Point at one for its full name, click to pick it."] },
    { at = "heroes.dungeons.strip", text = L["The picked place and the members who cleared it most."] },
    { at = "heroes.dungeons.atlas", text = L["Shows this place's bosses and what they drop."] },
  },
})

Help:Add("heroes.gear", {
  title = L["Gear"],
  purpose = L["Item level and enchants of everyone who shares their gear."],
  can = {
    L["See who has the best item level."],
    L["Check who is fully enchanted."],
    L["Watch how gear grew this month."],
  },
  tips = { L["Members who keep their gear private are not listed."] },
  waits = L["this page fills when guildmates share their gear."],
  steps = {
    { at = "heroes.gear.period", text = L["Compare with all time or one month."] },
    { at = "heroes.gear.tiles", text = L["Average and highest item level, and how many are fully enchanted."] },
    { at = "heroes.gear.table", text = L["Everyone ranked by item level, then the members with no shared gear. Point at a name for a card."] },
    { at = "heroes.gear.standouts", text = L["The guild's average, who has the most enchanted and who climbed most. Click a name for their page."] },
  },
})

Help:Add("heroes.pvp", {
  title = L["PvP"],
  purpose = L["Honorable kills, ranks, duels and battlegrounds of the guild."],
  can = {
    L["See who has the most honorable kills."],
    L["Compare duels won and lost."],
    L["See who played the most battlegrounds."],
  },
  tips = { L["Pick last month to see who was busy then."] },
  waits = L["this page fills when guildmates share their statistics."],
  steps = {
    { at = "heroes.pvp.period", text = L["Count all time or one month."] },
    { at = "heroes.pvp.tiles", text = L["Kills, duels won, battlegrounds and the highest rank."] },
    { at = "heroes.pvp.table", text = L["Everyone ranked. Point at a name for a card."] },
  },
})

Help:Add("heroes.reputation", {
  title = L["Reputation"],
  purpose = L["Where the guild stands with the factions of the world."],
  can = {
    L["See who is exalted with the most factions."],
    L["Compare standings between members."],
    L["Check how many factions the guild has met."],
  },
  tips = { L["Point at a tile for what it counts."] },
  waits = L["this page fills when guildmates share their reputation."],
  steps = {
    { at = "heroes.reputation.tiles", text = L["Factions met, and how many standings are honored or higher."] },
    { at = "heroes.reputation.table", text = L["Each member's standings, best first. Point at a name for a card."] },
  },
})

Help:Add("heroes.providers", {
  title = L["Providers"],
  purpose = L["The members who keep the guild supplied."],
  can = {
    L["See who supplied the most items."],
    L["See who was thanked the most."],
    L["Look at this week, this month or all time."],
  },
  tips = { L["A member who gives as a guildmate is counted but not listed."] },
  waits = L["this page fills when items go into the guild bank and members say thanks."],
  steps = {
    { at = "heroes.providers.period", text = L["This week, this month or all time."] },
    { at = "heroes.providers.sort", text = L["Order the board by items supplied or by thanks."] },
    { at = "heroes.providers.tiles", text = L["How many providers, items and thanks the board holds."] },
    { at = "heroes.providers.board", text = L["Each provider with what they gave. Point at a name for a card."] },
  },
})

Help:Add("heroes.mine", {
  title = L["My legend"],
  purpose = L["Your own titles, the ones within reach, and a comparison with one guildmate."],
  can = {
    L["See the titles you hold."],
    L["See how far you are from the next ones."],
    L["Compare yourself with one guildmate."],
  },
  tips = { L["Your titles show only while you share your statistics."] },
  waits = L["this page fills when you share your statistics."],
  steps = {
    { at = "heroes.mine.tiles", text = L["Your titles, best place and closest title."] },
    { at = "heroes.mine.titles", text = L["The titles you hold now."] },
    { at = "heroes.mine.reach", text = L["Titles that are close. Click one to open its board."] },
    { at = "heroes.mine.versus", text = L["Your numbers beside a guildmate's. The better one is ticked."] },
    { at = "heroes.mine.rival", text = L["Choose the guildmate to compare with."] },
  },
})

Help:Add("heroes.stats", {
  title = L["My statistics"],
  purpose = L["Your own numbers in groups, and what guildmates see of them on your page."],
  can = {
    L["See your numbers and your place in the guild."],
    L["Choose group by group what guildmates see."],
    L["Pin up to four numbers for your Profile tab."],
  },
  tips = { L["The road starts private: tick it to show it."] },
  steps = {
    { at = "heroes.stats.list", text = L["Your numbers. Tick a group to show it, click a pin to pin a number."] },
    { at = "heroes.stats.side", text = L["Your pinned numbers, and who sees what."] },
  },
})

---------------------------------------------------------------------------
-- Watchtower
---------------------------------------------------------------------------
Help:Add("watchtower.map", {
  title = L["Guild map"],
  purpose = L["Where your guildmates are in the world, drawn as pins on the map."],
  can = {
    L["See who is near you."],
    L["Switch to another zone's map."],
    L["Whisper or invite a guildmate."],
  },
  tips = { L["Positions are shared inside the guild only, never in instances. You can switch yours off in Settings, Privacy."] },
  waits = L["this page fills when guildmates share their location."],
  steps = {
    { at = "watchtower.map.tiles", text = L["Who is online, in your zone, in instances and sharing a location."] },
    { at = "watchtower.map.picker", text = L["Pick another zone where guildmates are right now."] },
    { at = "watchtower.map.box", text = L["Each pin is a guildmate. Point at one for a card."] },
    { at = "watchtower.map.near", text = L["Guildmates in your zone. Click a name to pick it."] },
    { at = "watchtower.map.whisper", text = L["Whisper the name you picked."] },
    { at = "watchtower.map.zones", text = L["Every zone with guildmates in it, the busiest first."] },
  },
})

Help:Add("watchtower.roll", {
  title = L["Roll call"],
  purpose = L["Every guildmate who is online, with where they are and what they are doing."],
  can = {
    L["Search by name, zone or note."],
    L["Sort by zone, name, level or rank."],
    L["See which classes are online."],
  },
  tips = { L["Click a class to show only that class."] },
  waits = L["this page fills when guildmates are online."],
  steps = {
    { at = "watchtower.roll.search", text = L["Type a name, a zone or a word from a note."] },
    { at = "watchtower.roll.sort", text = L["Choose how the list is ordered."] },
    { at = "watchtower.roll.tiles", text = L["Online now, different zones, away, plans for today, and who is in a dungeon, a raid or a city."] },
    { at = "watchtower.roll.list", text = L["Who is online and what they do. Point at a name for a card."] },
    { at = "watchtower.roll.classes", text = L["How many of each class are online."] },
  },
})

---------------------------------------------------------------------------
-- Friends' Hall
---------------------------------------------------------------------------
Help:Add("friends.camp", {
  title = L["Friends"],
  purpose = L["Everyone you play with, in the guild and beyond, and your own page."],
  can = {
    L["See which friends are online."],
    L["Open your own page or a friend's page."],
    L["Look for friends who use Hearthsquare."],
  },
  tips = { L["A friend who runs Hearthsquare can have a page too."] },
  waits = L["this page fills when you have friends on your friends list."],
  steps = {
    { at = "friends.camp.banner", text = L["Your hall's picture, seen by you alone."] },
    { at = "friends.camp.change", text = L["Swap the picture for another painting or one of your own."] },
    { at = "friends.camp.tiles", text = L["Friends online, friends with Hearthsquare, album pages, kudos and notes."] },
    { at = "friends.camp.list", text = L["Your game friends. Click one for more."] },
    { at = "friends.camp.hello", text = L["Asks your online friends whether they use Hearthsquare."] },
    { at = "friends.camp.mine", text = L["What others see of you."] },
    { at = "friends.camp.edit", text = L["Write about yourself and choose what to show."] },
  },
})

Help:Add("friends.pages", {
  title = L["Pages"],
  purpose = L["The album of pages your guildmates and friends made."],
  can = {
    L["Browse the pages in the album."],
    L["Search pages by name."],
    L["Open a page to leave kudos or a note."],
  },
  tips = { L["Pick Recently visited to find a page you looked at before."] },
  waits = L["this page fills when guildmates and friends make pages."],
  steps = {
    { at = "friends.pages.tiles", text = L["Pages in the album, guildmates, friends and new this week."] },
    { at = "friends.pages.search", text = L["Find a page by name."] },
    { at = "friends.pages.filter", text = L["Show all pages, guildmates, friends or pages you visited."] },
    { at = "friends.pages.album", text = L["Each card is a page. Click one to open it."] },
  },
})

Help:Add("friends.guestbook", {
  title = L["Guestbook"],
  purpose = L["The kudos and notes people left on your page."],
  can = {
    L["Read the notes left for you."],
    L["See who gave you kudos."],
    L["Open your own page."],
  },
  tips = { L["To remove a note, open your page and click the note."] },
  waits = L["this page fills when someone leaves a note or kudos on your page."],
  steps = {
    { at = "friends.guestbook.tiles", text = L["Kudos, notes, visitors and what came this week."] },
    { at = "friends.guestbook.list", text = L["Newest first. Click a name to visit that page."] },
    { at = "friends.guestbook.open", text = L["Opens your page as others see it."] },
  },
})

Help:Add("friends.people", {
  title = L["People I've Met"],
  purpose = L["A private book of players you grouped or traded with. Only you see it."],
  can = {
    L["Find someone again by name, guild or place."],
    L["Write a note about a player."],
    L["Whisper, invite or star a player."],
  },
  tips = { L["Nothing here is sent to anyone."],
    L["Right-click a player for more: your blacklist, Ignore, copy the name."],
    L["A player on your blacklist has a red mark. You are warned when they join your group or invite you."] },
  waits = L["this page fills as you group or trade with other players."],
  steps = {
    { at = "friends.people.tiles", text = L["People met, met this week, with a note, and dungeon runs together."] },
    { at = "friends.people.search", text = L["Type a name, a guild, a place or a word from your note."] },
    { at = "friends.people.list", text = L["Most recent first. A green dot means online now."] },
    { at = "friends.people.detail", text = L["How you met and how often you played together."] },
    { at = "friends.people.note", text = L["A note only you can read."] },
    { at = "friends.people.star", text = L["A star marks someone to remember. You get a notice when they join your group."] },
  },
})

---------------------------------------------------------------------------
-- Game Hall
---------------------------------------------------------------------------
Help:Add("games.play", {
  title = L["Play"],
  purpose = L["Play a quick game with a guildmate or a friend who is online."],
  can = {
    L["Pick a game and a player."],
    L["Play the computer on your own."],
    L["Lead an army in Banners over Azeroth."],
  },
  tips = { L["Both players need Hearthsquare. Games are free and nothing is staked."] },
  waits = L["this page fills when guildmates or friends with Hearthsquare are online."],
  steps = {
    { at = "games.play.banners", text = L["Banners over Azeroth, the war game: against the computer or with up to three guildmates."] },
    { at = "games.play.game", text = L["Pick Deathroll, Checkers or Chess."] },
    { at = "games.play.players", text = L["Pick someone who is online."] },
    { at = "games.play.invite", text = L["Sends the invite. They get a pop-up."] },
    { at = "games.play.computer", text = L["Play alone. It never counts for boards, titles or Crowns."] },
    { at = "games.play.invites", text = L["Invites sent to you wait here."] },
    { at = "games.play.mine", text = L["Open a running game again."] },
    { at = "games.play.party", text = L["Party Deathroll: one Deathroll for your whole group."] },
  },
})

Help:Add("games.party", {
  title = L["Party Deathroll"],
  purpose = L["A Deathroll for your whole party or raid, on the game's own /roll."],
  can = {
    L["Open a sign-up. Players join by typing 1 in group chat, or with Join."],
    L["Roll on your turn: /roll the number shown, or press Roll."],
    L["Whoever rolls 1 is out. The last one standing wins."],
  },
  tips = {
    L["A roll counts only from the player whose turn it is, from 1 to the number shown."],
    L["The caller can skip a turn, remove a player or end the game."],
    L["Outside a group, in a fight and where the game hides chat lines, the table waits."],
  },
})

Help:Add("games.records", {
  title = L["Records"],
  purpose = L["How your games went, and who you played against."],
  can = {
    L["See your wins and losses."],
    L["See your record in each game."],
    L["See how you did against each player."],
  },
  tips = { L["Games against the computer never count for boards, titles or Crowns."] },
  waits = L["this page fills when you finish a game against a player."],
  steps = {
    { at = "games.records.tiles", text = L["Games played, won, lost and your win rate."] },
    { at = "games.records.games", text = L["Your record in each game."] },
    { at = "games.records.opponents", text = L["The players you met at a table, and how it went."] },
  },
})

Help:Add("games.rules", {
  title = L["How to play"],
  purpose = L["The rules of each game, in plain words."],
  can = {
    L["Pick a game at the top."],
    L["Read the rules of every game."],
    L["Learn what the sealed dice are."],
  },
  tips = { L["A king is a piece that reached the far row. It moves backward too."] },
})

Help:Add("games.window", {
  title = L["Game window"],
  purpose = L["The table of your running game."],
  can = {
    L["Make your move on your turn."],
    L["Offer a draw or give up."],
    L["Play again when the game ends."],
  },
  tips = {
    L["Drag the title bar to move the window. Escape closes it, and the game goes on."],
    L["In Checkers, End move stops a chain of jumps where your piece stands."],
  },
  steps = {
    { at = "games.window.area", text = L["The game. The top line says whose turn it is."] },
    { at = "games.window.resign", text = L["Gives up the game. It asks first."] },
    { at = "games.window.sealed", text = L["The dice were sealed before the game, so nobody can cheat."] },
  },
})

Help:Add("games.chess", {
  title = L["Chess"],
  purpose = L["Chess for two on the tavern board. White moves first."],
  can = {
    L["Click a piece, then the square it moves to."],
    L["Castle by moving your king two squares."],
    L["Pick the piece your pawn becomes on the far row."],
  },
  tips = {
    L["Checkmate wins. Stalemate, the same position three times and 50 quiet moves are draws."],
    L["There is no clock. Take your time."],
    L["Against the computer nothing counts for boards, titles or Crowns."],
  },
  steps = {
    { at = "games.chess.board", text = L["The board, with your side at the bottom. Gold dots show where the piece in your hand can go."] },
    { at = "games.chess.taken", text = L["The other player, and the pieces they took from you."] },
    { at = "games.chess.moves", text = L["The last moves, written the way chess books write them."] },
    { at = "games.window.resign", text = L["Gives up the game. It asks first."] },
  },
})

---------------------------------------------------------------------------
-- Settings and Storage
---------------------------------------------------------------------------
Help:Add("settings", {
  title = L["Settings"],
  purpose = L["How Hearthsquare looks, what it shares and when it speaks up."],
  can = {
    L["Choose what you share with the guild."],
    L["Change how Hearthsquare looks."],
    L["Switch notices and sounds on or off."],
  },
  tips = {
    L["Point at any setting to read what it does. Under Help you can start the tutorials again."],
    L["Milestones: Notifications has a switch for each kind of big moment you want to see. Privacy decides whether your own are announced."],
    L["In a guild with more than 50 active members only the big moments pop up. Settings, Notifications changes it."],
    L["A milestone notice shows for a few seconds. Let it go and the moment is kept: click the number on the minimap button to see it. Click the notice away and it is not."],
  },
  steps = {
    { at = "settings.search", text = L["Type a word to find a setting in any group."] },
    { at = "settings.reset", text = L["Puts every setting back to its default. It asks first."] },
    { at = "settings.categories", text = L["The groups of settings. Privacy has a switch for each kind of data."] },
    { at = "settings.list", text = L["The settings of the group you picked. Point at one to read more."] },
  },
})

Help:Add("lootatlas", {
  title = L["Loot Atlas"],
  purpose = L["Where to go for loot at your level, and how far your loot lists are."],
  can = {
    L["See which dungeons fit your level."],
    L["Open a dungeon in the Loot Atlas with one click."],
    L["See what is still to get on your loot lists."],
  },
  tips = { L["The gold button beside the search box opens the Loot Atlas from every page."] },
  steps = {
    { at = "lootatlas.tiles", text = L["What the Atlas knows, and how many items of your lists are still to get."] },
    { at = "lootatlas.places", text = L["Dungeons for your level come first. Click one to open it in the Atlas."] },
    { at = "lootatlas.lists", text = L["Your Wishlist and your own lists. Click one to open it."] },
    { at = "lootatlas.open", text = L["Opens the Loot Atlas window."] },
  },
})

Help:Add("storage", {
  title = L["Storage"],
  purpose = L["How much memory and disk space Hearthsquare uses, and how to tidy it."],
  can = {
    L["See how much each kind of data takes."],
    L["Clear data that fills in again later."],
    L["Read the performance report."],
  },
  tips = {
    L["Guild records can't be cleared here, because guildmates would send them back."],
    L["On a slow computer, Guild data in Settings chooses when guild data comes in."],
  },
  steps = {
    { at = "storage.tiles", text = L["Memory in use, saved data, how many sections and the biggest one."] },
    { at = "storage.list", text = L["Each kind of saved data and its share. Point at a row to read more."] },
    { at = "storage.clear", text = L["Clears that data. It asks first and it fills in again over time."] },
    { at = "storage.perf", text = L["What Hearthsquare has been doing, in plain numbers."] },
  },
})

Help:Add("about", {
  title = L["About"],
  purpose = L["Which version you have, its licence, and where its data and art come from."],
  can = {
    L["See the version of Hearthsquare you run."],
    L["Read the licence."],
    L["Copy the address of the loot data source."],
  },
  tips = { L["Type /hsq about to open this page."] },
  steps = {
    { at = "about.head", text = L["The name and the version, to quote when you report a problem."] },
    { at = "about.list", text = L["The licence, the data sources, what it was made with, and thanks."] },
  },
})

Help:Add("features", {
  title = L["Features"],
  purpose = L["Choose which parts of Hearthsquare run, so it costs as little as you like."],
  can = {
    L["Pick a profile: Everything, Balanced, Raid night only or Minimal."],
    L["Switch a single feature off or on."],
    L["Read what each feature cost in the last minute."],
  },
  tips = {
    L["A switched-off feature does no work. Its page says so, with a button that turns it on."],
    L["The roster, rights and guild records always run, so your guild's records stay in step."],
  },
  steps = {
    { at = "features.profile", text = L["Pick a profile here. It sets every switch below at once."] },
    { at = "features.list", text = L["Each feature: what it does, its messages and time in the last minute, and its switch."] },
    { at = "features.switch", text = L["Turns this feature off or on at once. No reload is needed."] },
  },
})

---------------------------------------------------------------------------
-- Pop-up windows: Loot Atlas, loot session, character page
---------------------------------------------------------------------------
Help:Add("atlas", {
  title = L["Loot Atlas"],
  purpose = L["What drops where, in every dungeon and raid."],
  can = {
    L["Browse a dungeon or raid boss by boss."],
    L["Search every item at once."],
    L["Put items on your Wishlist."],
  },
  tips = { L["Where I am jumps to the dungeon or raid you are standing in."] },
  steps = {
    { at = "atlas.places", text = L["Your lists, every item, then the dungeons and raids. Pick one."] },
    { at = "atlas.bosses", text = L["The picked place, its bosses and what is known about it."] },
    { at = "atlas.tabs", text = L["Gear, recipes, the rest, and quests."] },
    { at = "atlas.items", text = L["The items that drop. Click one to pick it."] },
    { at = "atlas.add", text = L["Puts the picked item on your Wishlist."] },
    { at = "atlas.search", text = L["Type part of an item name to search every place."] },
  },
})

Help:Add("lootsession", {
  title = L["Loot session"],
  purpose = L["Hand out a boss's loot fairly, with the guild's rules."],
  can = {
    L["See who wants each item."],
    L["Award an item as the rules suggest."],
    L["Give an item to another player, or undo an award."],
  },
  tips = { L["Items from the boss's loot window are added for you."] },
  needs = L["Officers and the team's raid leaders only."],
  waits = L["this window fills when items are added to the session."],
  steps = {
    { at = "lootsession.items", text = L["The items in this session. Click one to pick it."] },
    { at = "lootsession.answers", text = L["Who wants it, with roll, Warmarks and what they wear."] },
    { at = "lootsession.suggestion", text = L["Who the rules favor, and why."] },
    { at = "lootsession.timer", text = L["The time left to answer. Skip closes the item for everyone. Once closed, it says who did not answer."] },
    { at = "lootsession.award", text = L["Gives the item to the suggested player."] },
    { at = "lootsession.give", text = L["Gives it to the player you picked instead."] },
    { at = "lootsession.undo", text = L["Takes an award back. It asks first."] },
  },
})

Help:Add("membercard", {
  title = L["Member card"],
  purpose = L["A quick look at one guildmate: who they are, their notes, gear and recent loot."],
  can = {
    L["Read what they wrote about themselves, their gear and recent loot."],
    L["Open their character page, whisper them or invite them."],
    L["Officers can edit notes and change ranks."],
  },
  tips = { L["Drag the card to move it. Escape closes it."] },
  steps = {
    { at = "membercard.header", text = L["Their name, level, class and rank, and when they were last seen."] },
    { at = "membercard.about", text = L["What they wrote about themselves."] },
    { at = "membercard.notes", text = L["The public note, and the officer note if you may read it."] },
    { at = "membercard.page", text = L["Opens their character page in full."] },
    { at = "membercard.whisper", text = L["Starts a whisper to them."] },
    { at = "membercard.gear", text = L["Reads their gear when they are near, or asks their addon for it."] },
  },
})

Help:Add("charpage", {
  title = L["Character page"],
  purpose = L["One player in full: gear, standing and the page they wrote."],
  can = {
    L["Read their page, showcase, guestbook, numbers and talents."],
    L["Leave kudos or a note."],
    L["Whisper them or invite them."],
  },
  tips = { L["Your own page opens here too. Edit my page changes it."] },
  steps = {
    { at = "charpage.tiles", text = L["Item level, achievements, Warmarks and attendance."] },
    { at = "charpage.tabs", text = L["Their profile, their best loot, their guestbook, their statistics and their talents."] },
    { at = "charpage.profile", text = L["What they wrote about themselves."] },
    { at = "charpage.note", text = L["Leaves a note in their guestbook."] },
    { at = "charpage.kudos", text = L["Gives them kudos."] },
    { at = "charpage.edit", text = L["On your own page: write about yourself and choose what to show."] },
  },
})
