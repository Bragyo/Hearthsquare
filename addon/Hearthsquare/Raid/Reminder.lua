-- Event reminders (docs/NEXT-PLAN.md, item 3): a toast on your own screen
-- before an event you signed up for, and, for members who may manage events,
-- an optional reminder line in guild chat. No addon message, no ledger record.
-- The pure functions (Due, StartsIn, ToastText, ChatLine, SeenIn) are what the
-- tests reach; the module only wires them to the clock, the chat and the screen.
local _, HSQ = ...
local Reminder = HSQ:NewModule("Reminder")
local L, Util, Settings = HSQ.L, HSQ.Util, HSQ.Settings

Reminder.TAG = "[Hearthsquare]"     -- fixed and never translated: how other clients recognise the line
Reminder.LAST_MIN = 5               -- the second toast
Reminder.CHAT_MIN = 30              -- the guild chat line comes this long before the start
Reminder.CHAT_BYTES = 250           -- the game allows 255
Reminder.SEEN_WINDOW = 600          -- ten minutes: a line already in guild chat counts
Reminder.SPREAD = 20                -- seconds of random wait before posting
Reminder.KEEP_DAYS = 2              -- saved marks of older events are dropped

Settings:Define({
  key = "events.remind", category = "notifications", default = true,
  label = "Event reminders",
  help = "A pop-up before an event you signed up for starts: at the time chosen below and again 5 minutes before the start.",
})
Settings:Define({
  key = "events.remindFirst", category = "notifications", type = "choice", default = 30,
  choices = {
    { value = 15, label = "15 minutes before" },
    { value = 30, label = "30 minutes before" },
    { value = 60, label = "60 minutes before" },
  },
  label = "First event reminder",
  help = "How long before an event starts the first reminder comes. The second one always comes 5 minutes before.",
})
Settings:Define({
  key = "events.chatRemind", category = "notifications", scope = "char", default = false,
  label = "Post event reminders to guild chat",
  help = "Thirty minutes before a guild event starts, this client posts one line to guild chat with the title, the time left and how many signed up. Only one member's line appears: if someone else posted it first, yours stays quiet.",
  visible = function() return Reminder.MayPost() end,
})

---------------------------------------------------------------------------
-- Pure functions
---------------------------------------------------------------------------
-- Whole minutes left, at least 1 while the event has not started.
function Reminder.Minutes(left)
  if type(left) ~= "number" or left <= 0 then return 0 end
  return math.max(1, math.ceil(left / 60))
end

-- The reminder times, in minutes, biggest first.
function Reminder.Marks(firstMin)
  if firstMin ~= 15 and firstMin ~= 30 and firstMin ~= 60 then firstMin = 30 end
  return { firstMin, Reminder.LAST_MIN }
end

-- Which reminder times have come for an event with `left` seconds to go and
-- have not been shown yet (`done` is a table [minutes] = true). Nil when none.
-- Several at once (a login close to the start) are all returned, so they are
-- all marked done and only one toast is shown.
function Reminder.Due(left, firstMin, done)
  if type(left) ~= "number" or left <= 0 then return nil end
  done = type(done) == "table" and done or {}
  local out = {}
  for _, m in ipairs(Reminder.Marks(firstMin)) do
    if left <= m * 60 and not done[m] then out[#out + 1] = m end
  end
  return #out > 0 and out or nil
end

-- "starts in 25 minutes", a lower-case fragment (hub card, chat line).
function Reminder.StartsIn(left)
  return HSQ.Util.Plural(Reminder.Minutes(left), L["starts in 1 minute"], L["starts in %d minutes"])
end

-- The toast body: "Starts in 25 minutes" (its title is the event's title).
function Reminder.ToastText(left)
  return HSQ.Util.Plural(Reminder.Minutes(left), L["Starts in 1 minute"], L["Starts in %d minutes"])
end

local function plainText(text)
  text = tostring(text or "")
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|", ""):gsub("[\r\n]+", " "))
end

-- Cut to at most `max` bytes without splitting a UTF-8 character.
local function cut(text, max)
  if #text <= max then return text end
  local n = max
  while n > 0 do
    local b = text:byte(n + 1)
    if not b or b < 128 or b >= 192 then break end
    n = n - 1
  end
  return text:sub(1, n)
end

-- The title as it goes into the chat line (and as other clients look for it).
function Reminder.ChatTitle(title) return cut(plainText(title), 60) end

-- Signed up (yes or tentative) in a sign-up table.
function Reminder.Count(signups)
  local n = 0
  for _, s in pairs(type(signups) == "table" and signups or {}) do
    if type(s) == "table" and (s.status == "yes" or s.status == "tentative") then n = n + 1 end
  end
  return n
end

-- "[Hearthsquare] Molten Core starts in 30 minutes, 12 signed up." Never over CHAT_BYTES.
function Reminder.ChatLine(title, left, signed)
  local tail = " " .. Reminder.StartsIn(left) .. ", "
    .. HSQ.Util.Plural(signed or 0, L["1 signed up"], L["%d signed up"]) .. "."
  local head = Reminder.TAG .. " "
  local room = Reminder.CHAT_BYTES - #head - #tail
  return head .. cut(Reminder.ChatTitle(title), math.max(0, room)) .. tail
end

-- Has a reminder for this title been said in guild chat in the last
-- `window` seconds? `messages` is the Chat module's list ({ t, n, m }).
-- The line must hold the tag, a space, then the title and a space (the rest
-- is in the poster's language). `others` (optional) are the titles of the
-- other upcoming events: when one of them is a longer match at that place
-- ("Molten Core 2" against "Molten Core"), the line is that event's.
function Reminder.SeenIn(messages, title, now, window, others)
  window = window or Reminder.SEEN_WINDOW
  local want = Reminder.ChatTitle(title)
  if want == "" then return false end
  local longer = {}
  for _, o in ipairs(type(others) == "table" and others or {}) do
    if type(o) == "table" then o = o.title end
    if type(o) == "string" then
      local t = Reminder.ChatTitle(o)
      if #t > #want and t:sub(1, #want) == want then longer[#longer + 1] = t end
    end
  end
  local head = Reminder.TAG .. " "
  for i = #(messages or {}), 1, -1 do
    local m = messages[i]
    if type(m) == "table" and type(m.m) == "string" then
      if type(m.t) == "number" and now - m.t > window then break end
      local text = plainText(m.m)
      local at = text:find(head, 1, true)
      if at then
        local rest = text:sub(at + #head)
        if rest:sub(1, #want + 1) == want .. " " then
          local theirs = false
          for _, t in ipairs(longer) do
            if rest:sub(1, #t + 1) == t .. " " then theirs = true; break end
          end
          if not theirs then return true end
        end
      end
    end
  end
  return false
end

-- May this member post a reminder line (the right to manage events)?
function Reminder.MayPost()
  local P = HSQ.Permissions
  return P ~= nil and P:Can("events.manage") and true or false
end

-- Not in combat and not inside a dungeon or raid, where chat is refused.
function Reminder.CanPostNow()
  if _G.InCombatLockdown and _G.InCombatLockdown() then return false end
  if _G.IsInInstance then
    local ok, inside = pcall(_G.IsInInstance)
    if ok and inside then return false end
  end
  return true
end

---------------------------------------------------------------------------
-- Saved marks (per character): [event id] = { when, marks = { [min] = true }, chat = true }
---------------------------------------------------------------------------
local function marks(now)
  local char = HSQ.DB.char
  if type(char.eventReminded) ~= "table" then char.eventReminded = {} end
  local store = char.eventReminded
  for id, e in pairs(store) do
    if type(e) ~= "table" or type(e.when) ~= "number" or e.when < now - Reminder.KEEP_DAYS * 86400 then store[id] = nil end
  end
  return store
end

-- The saved marks of an event. When the event was moved to another time, the
-- marks of the old time no longer count: the reminders come again.
local function entry(store, ev)
  local e = store[ev.id]
  if type(e) ~= "table" then e = {}; store[ev.id] = e end
  if e.when ~= ev.when then e.marks, e.chat = nil, nil end
  e.when, e.marks = ev.when, type(e.marks) == "table" and e.marks or {}
  return e
end

-- The saved marks of an event at this time, or nil (marks of another time do not count).
local function current(store, ev)
  local e = store[ev.id]
  if type(e) == "table" and (ev.when == nil or e.when == ev.when) then return e end
end

-- Has this client already posted (or seen) the chat line? With `when`, only
-- a mark for that start time counts.
function Reminder:PostedChat(evId, when)
  local e = current(marks(Util.Now()), { id = evId, when = when })
  return e ~= nil and e.chat == true
end

---------------------------------------------------------------------------
-- On my own screen
---------------------------------------------------------------------------
function Reminder:CheckToasts(now)
  now = now or Util.Now()
  if not Settings:Get("events.remind") then return 0 end
  local Events = HSQ.Events
  if not (Events and Events.Upcoming and HSQ.Members) then return 0 end
  local store, shown = marks(now), 0
  for _, ev in ipairs(Events:Upcoming()) do
    local mine = Events:Signups(ev.id)[HSQ.Members.me]
    if mine and (mine.status == "yes" or mine.status == "tentative") then
      local e = current(store, ev)
      local due = Reminder.Due(ev.when - now, Settings:Get("events.remindFirst"), e and e.marks)
      if due then
        e = entry(store, ev)
        for _, m in ipairs(due) do e.marks[m] = true end
        shown = shown + 1
        if HSQ.Notify then
          HSQ.Notify:Show({ title = plainText(ev.title), text = Reminder.ToastText(ev.when - now),
            icon = "Interface\\Icons\\Ability_Warrior_BattleShout",
            onClick = function() HSQ.MainWindow:Open("warroom") end })
        end
      end
    end
  end
  return shown
end

---------------------------------------------------------------------------
-- Guild chat
---------------------------------------------------------------------------
Reminder.pending = {}

-- The decision just before posting (also run after the random wait). Returns
-- "post", "seen", "done", "off", "right", "early", "busy" or "gone".
function Reminder:Judge(ev, now)
  if not Settings:Get("events.chatRemind") then return "off" end
  if not Reminder.MayPost() then return "right" end
  local left = ev.when - now
  if left <= 0 or left > Reminder.CHAT_MIN * 60 then return "early" end
  if self:PostedChat(ev.id, ev.when) then return "done" end
  if not Reminder.CanPostNow() then return "busy" end
  local Chat = HSQ.Chat
  if Chat and Chat.Messages then
    local others, Events = {}, HSQ.Events
    if Events and Events.Upcoming then
      for _, o in ipairs(Events:Upcoming() or {}) do
        if type(o) == "table" and o.id ~= ev.id and type(o.title) == "string" then others[#others + 1] = o.title end
      end
    end
    if Reminder.SeenIn(Chat:Messages("GUILD"), ev.title, now, nil, others) then return "seen" end
  end
  return "post"
end

-- Say the line now (no waiting). Returns true when it was sent.
function Reminder:Post(ev, now)
  local verdict = self:Judge(ev, now)
  local store = marks(now)
  if verdict == "seen" then
    entry(store, ev).chat = true -- somebody else did it: never again from here
    return false
  end
  if verdict ~= "post" then return false end
  local signed = Reminder.Count(HSQ.Events:Signups(ev.id))
  local line = Reminder.ChatLine(ev.title, ev.when - now, signed)
  if not Util.SendChat(line, "GUILD") then return false end
  entry(store, ev).chat = true
  return true
end

-- Called every minute: for each event now inside the window, wait a random
-- 0 to 20 seconds, then decide again and post.
function Reminder:CheckChat(now)
  now = now or Util.Now()
  if not Settings:Get("events.chatRemind") or not Reminder.MayPost() then return 0 end
  local Events = HSQ.Events
  if not (Events and Events.Upcoming) then return 0 end
  local started = 0
  for _, ev in ipairs(Events:Upcoming()) do
    local left = ev.when - now
    if left > 0 and left <= Reminder.CHAT_MIN * 60 and not Reminder.pending[ev.id] and not self:PostedChat(ev.id, ev.when) then
      Reminder.pending[ev.id] = true
      started = started + 1
      local id = ev.id
      C_Timer.After(Util.Jitter(0, Reminder.SPREAD), function()
        Reminder.pending[id] = nil
        if HSQ.asleep and HSQ.asleep.Reminder then return end
        local again = Events:Get(id)
        if again then Reminder:Post(again, Util.Now()) end
      end)
    end
  end
  return started
end

function Reminder:Tick()
  local now = Util.Now()
  self:CheckToasts(now)
  self:CheckChat(now)
end

function Reminder:OnEnable()
  HSQ:Ticker(60, function() Reminder:Tick() end)
  -- right after login, once the roster and the ledger have settled
  C_Timer.After(20, function()
    if not (HSQ.asleep and HSQ.asleep.Reminder) then Reminder:Tick() end
  end)
end
