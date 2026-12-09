local _, HSQ = ...
---------------------------------------------------------------------------
-- The stand-in: a guildmate's 3D character built from what their addon
-- shares (race, body type and the gear they wear) when the game cannot draw
-- them, because they are far away. The game never shares another player's
-- face, hair or skin: those are the plain default of the race (the user chose
-- "race, sex and gear", 2026-12-09). The painting stays wherever nothing can
-- be built: no shared gear, gear kept private, or the game would not dress
-- the body.
--
-- How the body is made (every call checked on WoW: Forever with the wow tools):
--   * the scene is the game's own character sheet scene (595, as
--     ModelSceneUtil.SetUpCharacterSheetScene uses it), so every race and body
--     type gets the game's own camera; the actor is picked by race and body
--     type the way ModelSceneMixin:GetPlayerActor does;
--   * same body type as mine: my own body recast as their race, undressed
--     (SetModelByUnit("player", ..., customRaceID), what the game's shop does
--     for its previews of another race), then dressed with TryOn;
--   * the other body type: the plain body of their race and body type
--     (SetModelByCreatureDisplayID), dressed with TryOn. Whether the game
--     dresses such a body is not known yet: the game's own list of what the
--     body wears decides, and an undressed body is never shown.
---------------------------------------------------------------------------
local StandIn = {}
HSQ.StandIn = StandIn
local Util = HSQ.Util

StandIn.SCENE = 595
-- Plain bodies: race number -> { male, female } creature displays (the
-- tavern try-out made a body from each one it used on Forever).
StandIn.BODIES = {
  [1] = { 49, 50 }, [2] = { 51, 52 }, [3] = { 53, 54 }, [4] = { 55, 56 }, [5] = { 57, 58 },
  [6] = { 59, 60 }, [7] = { 1563, 1564 }, [8] = { 1478, 1479 }, [10] = { 15476, 15475 },
  [11] = { 16125, 16126 },
}
-- What is put on, in this order (shirt under the chest, tabard over it; rings,
-- trinkets, neck and ranged do not show).
StandIn.DRESS = { 4, 5, 19, 7, 8, 9, 10, 6, 3, 1, 15, 16, 17 }
local HANDS = { [16] = "MAINHANDSLOT", [17] = "SECONDARYHANDSLOT" }
local TRY_OK, TRY_PENDING = 0, 3   -- the game's ItemTryOnReason
StandIn.PASSES = 3                 -- tries for items the game is still loading
StandIn.PASS_WAIT = 1.5
StandIn.LOAD_WAIT, StandIn.LOAD_TRIES = 0.25, 16

-- Nothing here may raise an error: every call into the game goes through this.
local function call(obj, method, ...)
  local fn = obj and obj[method]
  if type(fn) ~= "function" then return false end
  local ok, a = pcall(fn, obj, ...)
  if not ok or Util.IsSecret(a) then return false end
  return true, a
end

-- What can be built from a guildmate's shared gear, or nil.
-- mySex: UnitSex("player") (2 male, 3 female), as the gear record has it.
function StandIn.Plan(gear, mySex)
  if type(gear) ~= "table" then return nil end
  local raceId, sex = tonumber(gear.raceId), tonumber(gear.sex)
  if not raceId or (sex ~= 2 and sex ~= 3) then return nil end
  local items = {}
  local slots = type(gear.slots) == "table" and gear.slots or {}
  for _, slot in ipairs(StandIn.DRESS) do
    local link = slots[slot]
    if type(link) == "string" and link:find("item:", 1, true) then
      items[#items + 1] = { slot = slot, link = link, hand = HANDS[slot] }
    end
  end
  local plan = { raceId = raceId, race = type(gear.race) == "string" and gear.race or nil, sex = sex, items = items }
  if sex == mySex then
    plan.how = "recast"
  else
    local body = StandIn.BODIES[raceId]
    if not body then return nil end
    plan.how, plan.display = "display", body[sex - 1]
  end
  local links = {}
  for i, it in ipairs(items) do links[i] = it.link end
  plan.key = table.concat({ plan.how, raceId, sex, table.concat(links, ",") }, "|")
  return plan
end

-- How many slots of a dressed body show an item, as the game tells it; nil
-- when the game gives no list.
function StandIn.Worn(actor)
  local ok, list = call(actor, "GetItemTransmogInfoList")
  if not ok or type(list) ~= "table" then return nil end
  local seen, worn = 0, 0
  for _, info in pairs(list) do
    local id = type(info) == "table" and info.appearanceID
    if type(id) == "number" and not Util.IsSecret(id) then
      seen = seen + 1
      if id > 0 then worn = worn + 1 end
    end
  end
  if seen == 0 then return nil end
  return worn
end

-- Build the plan on a ModelScene. done(ok, note) is called once: ok when the
-- body stands dressed, false when nothing should be shown. A later Build on the
-- same scene makes the earlier one stop quietly.
function StandIn.Build(scene, plan, done)
  scene.standInGen = (scene.standInGen or 0) + 1
  local gen = scene.standInGen
  local note = { how = plan.how, race = plan.raceId, sex = plan.sex, items = #plan.items, on = 0, pending = 0, refused = 0 }
  local finished = false
  local function finish(ok, why)
    if finished or scene.standInGen ~= gen then return end
    finished = true
    note.ok, note.why = ok, why
    StandIn.Note(note)
    done(ok, note)
  end
  local function current() return not finished and scene.standInGen == gen end

  if not call(scene, "TransitionToModelSceneID", StandIn.SCENE, 1, 1, true) then return finish(false, "scene") end
  local okActor, actor = call(scene, "GetPlayerActor", nil, nil, plan.race, plan.sex)
  if not okActor or type(actor) ~= "table" then return finish(false, "actor") end
  local made, answer
  if plan.how == "recast" then
    -- my body as their race: weapons sheathed, undressed, weapons kept, my own form, no bow string
    made, answer = call(actor, "SetModelByUnit", "player", true, false, false, true, false, plan.raceId)
  else
    made, answer = call(actor, "SetModelByCreatureDisplayID", plan.display, false)
  end
  if not made or answer == false then return finish(false, "body") end

  local results = {}
  local function dress(pass)
    if not current() then return end
    if pass == 1 then call(actor, "Undress", true) end
    local pending = 0
    for _, it in ipairs(plan.items) do
      if results[it.slot] ~= TRY_OK then
        local ok, r
        if it.hand then ok, r = call(actor, "TryOn", it.link, it.hand) else ok, r = call(actor, "TryOn", it.link) end
        results[it.slot] = ok and r or false
        if ok and r == TRY_PENDING then pending = pending + 1 end
      end
    end
    if pending > 0 and pass < StandIn.PASSES then
      C_Timer.After(StandIn.PASS_WAIT, function() dress(pass + 1) end)
      return
    end
    local on, refused = 0, 0
    for _, r in pairs(results) do
      if r == TRY_OK then on = on + 1 elseif r ~= TRY_PENDING then refused = refused + 1 end
    end
    note.on, note.pending, note.refused = on, pending, refused
    call(actor, "SetSheathed", true, false)
    -- a body in underwear while they wear gear is never shown
    if #plan.items > 0 and on == 0 then return finish(false, "undressed") end
    if plan.how == "display" then
      local worn = StandIn.Worn(actor)
      note.worn = worn
      if worn == 0 then return finish(false, "not worn") end
    end
    finish(true)
  end

  -- dress once the body has loaded (the game loads it a moment after it is asked)
  local tries = 0
  local function whenLoaded()
    if not current() then return end
    local okLoaded, loaded = call(actor, "IsLoaded")
    if okLoaded and loaded == false and tries < StandIn.LOAD_TRIES then
      tries = tries + 1
      C_Timer.After(StandIn.LOAD_WAIT, whenLoaded)
      return
    end
    dress(1)
  end
  whenLoaded()
end

-- Stop whatever Build is under way on this scene.
function StandIn.Stop(scene)
  if scene then scene.standInGen = (scene.standInGen or 0) + 1 end
end

-- What the game answered, for a look after a try in the game.
function StandIn.Note() end
--@dev@
-- Development builds only (the release packager removes this block): the last
-- twenty answers go to the Sandbox's saved data (HSQ_SandboxDB.standIn), read
-- after a /reload. No names: race, body type, how, and the counts.
function StandIn.Note(note)
  local db = _G.HSQ_SandboxDB
  if type(db) ~= "table" then return end
  if type(db.standIn) ~= "table" then db.standIn = {} end
  local copy = {}
  for k, v in pairs(note) do copy[k] = v end
  copy.at = type(date) == "function" and date("%Y-%m-%d %H:%M:%S") or nil
  table.insert(db.standIn, copy)
  while #db.standIn > 20 do table.remove(db.standIn, 1) end
end
--@end-dev@
