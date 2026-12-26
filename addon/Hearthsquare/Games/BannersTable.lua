-- Banners over Azeroth: a war between guildmates (two to four players, with the
-- computer in the seats that are left, and watchers). The player who opens the table is
-- the table master. Orders go by whisper from addon to addon, never through chat.
--
-- Every client runs the same rules (Games/BannersRules.lua) on the same orders. The
-- table master takes only the next legal order of the player whose turn it is; every
-- other client checks each order again before it counts. Dice between players come out
-- of two secrets (Games/BannersFair.lua). What gets lost on the way is asked for again:
-- a client that is behind pulls the missing orders, up to eight at a time.
-- This file knows no frames and no roster: Games/Banners.lua hands both in (T.endpoint).
local _, HSQ = ...
local T = {}
HSQ.BannersTable = T
local F = HSQ.BannersFair

local function integer(x, lo, hi)
  return type(x)=="number" and x>=lo and x<=hi and x%1==0
end

-- Not in a fight (Games/Banners.lua; tests replace it).
function T.available()
  return not (_G.InCombatLockdown and _G.InCombatLockdown())
end

local modes={cities=true,short=true,last=true,alliance=true}
local function config(d, count, seed)
  if type(d)~="table" or not modes[d.mode or "cities"] or type(d.races)~="table"
    or not integer(count,2,4) or not integer(#d.races,count,4)
    or not integer(seed,1,2147483646) then return end
  local c={map=d.map or "world",mode=d.mode or "cities",races={},levels={},count=count,seed=seed}
  if type(c.map)~="string" or (d.levels~=nil and type(d.levels)~="table") then return end
  for i=1,#d.races do
    local race,level=d.races[i],d.levels and d.levels[i] or "normal"
    if type(race)~="string" or type(level)~="string" then return end
    c.races[i],c.levels[i]=race,level
  end
  return c
end

-- Replay deals and CPU choices from a common seed. Online battle rolls use a
-- separate stream verified against the paired contributions for that order.
local function build(c,seat,session,manual)
  if not c or not integer(seat,0,c.count) then return nil,"options" end
  local seed,humans=c.seed,{}
  local function random(lo,hi)
    if session and session.roll then return session.roll(lo,hi) end
    seed=seed*16807%2147483647
    return lo+math.floor(seed*(hi-lo+1)/2147483647)
  end
  for i=1,c.count do humans[i]=true end
  local core,why=HSQ.BannersRules.new({map=c.map,mode=c.mode,races=c.races,levels=c.levels,
    humans=humans,random=random,manualDefense=manual==true})
  if not core then return nil,why end
  local game={network=true,host=seat==1,localSeat=seat,players=c.count,
    map=core.map,races=core.races,levels=core.levels,mode=c.mode,last=core.last,income=core.income}
  game.cpu={}
  for i=1,#c.races do game.cpu[i]=not humans[i] end
  local actor,finished
  local turn,round,remaining,defense
  local function left()
    if finished or not humans[actor] or game.stopped then return end
    return defense or remaining
  end
  function game.clockText()
    local t=left()
    if t and t>0 then
      local seconds=math.ceil(t)
      return string.format("%d:%02d",math.floor(seconds/60),seconds%60)
    end
  end
  function game.elapsed(dt)
    local t=left()
    if not t or t<=0 or game.paused() or type(dt)~="number" or dt~=dt or dt<=0 then return false end
    if dt>=t and not T.available() then return false end
    t=math.max(0,t-dt)
    if defense then defense=t else remaining=t end
    return t==0
  end
  local function sync()
    local s=core.view(game.localSeat)
    finished=s.phase=="finished"
    if s.seat~=turn or s.round~=round then turn,round,remaining=s.seat,s.round,c.turnSeconds end
    defense=s.phase=="battle" and s.battle.manual and c.defenseSeconds or nil
    actor=s.phase=="battle" and s.battle.manual and s.battle.defender or s.seat
  end
  sync()
  if session then
    function session.actor() return actor end
    function session.seconds() return math.ceil(left() or 0) end
    function session.reset(seconds)
      if not integer(seconds,0,600) then return end
      if defense then defense=seconds else remaining=seconds end
    end
    function session.control(index,cpu)
      if not integer(index,1,c.count) or type(cpu)~="boolean" or game.cpu[index]==cpu then return false end
      if finished or core.view().phase=="battle" then return false end
      if not core.setHuman(index,not cpu) then return false end
      game.cpu[index],humans[index]=cpu,not cpu
      sync()
      return true
    end
    function session.legal(a,player)
      if not a or actor~=player or finished then return false end
      if not humans[player] then return a.kind=="cpu" end
      if a.kind=="cpu" then return false end
      if a.kind=="attack" then
        local cell=core.view().pos[a.from]
        return cell and core.canAttack(a.from,a.to,player)
          and (a.n==nil or integer(a.n,1,math.min(3,cell.armies-1)))
      elseif a.kind=="defend" then
        local s=core.view()
        return s.phase=="battle" and s.battle.manual and integer(a.n,1,s.battle.defenseMax)
      end
      return true
    end
  end
  function game.view() return core.view(game.localSeat) end
  function game.paused()
    return game.stopped or game.sleeping or (session and session.blocked()) or false
  end
  function game.waiting()
    return game.paused() or (not finished and (game.localSeat~=actor or not humans[actor])) or false
  end
  function game.computerTurn()
    return game.host and not finished and not humans[actor] and not game.paused()
  end
  -- The UI has already established the active seat for this paint. Many
  -- candidate links can be inspected without polling the roster per link.
  -- These pure queries cannot submit an order or change any seat.
  if session then
    function game.routeChecks()
      return core.canAttack,core.canMarch
    end
  end
  function game.canAttack(from,to)
    return not game.waiting() and core.canAttack(from,to,game.localSeat)
  end
  function game.canMarch(from,to)
    return not game.waiting() and core.canMarch(from,to,game.localSeat)
  end
  local function apply(a,player)
    if finished or actor~=player then return false,"turn" end
    local ok,reason
    if humans[player] then ok,reason=core.play(a,player)
    elseif a.kind=="cpu" then ok,reason=core.step()
    else return false,"action" end
    if ok then sync() end
    return ok,reason
  end
  function game.play(a)
    if not humans[game.localSeat] or game.waiting() or not T.available() then return false,"turn" end
    if session then return session.submit(a,actor) end
    return apply(a,actor)
  end
  function game.step()
    if not game.computerTurn() or not T.available() then return false,"turn" end
    if session then return session.submit({kind="cpu"},actor) end
    return apply({kind="cpu"},actor)
  end
  return game,apply
end

-- Only complete mandatory orders. Do not launch an unsubmitted attack or march.
-- The current legal selection wins. With no selection, muster on the strongest
-- friendly land (stable ID tie break) and transfer the legal minimum on capture.
local function mandatory(s,p,commit)
  if s.phase=="battle" then
    local max=s.battle.defenseMax
    if not commit({kind="defend",n=integer(p.n,1,max) and p.n or max}) then return end
  else
    if s.phase=="muster" then
      local to=p.to
      if not to or not s.pos[to] or s.pos[to].owner~=s.seat then
        to=nil
        for id,c in pairs(s.pos) do
          if c.owner==s.seat and (not to or c.armies>s.pos[to].armies
            or (c.armies==s.pos[to].armies and id<to)) then to=id end
        end
      end
      if not commit({kind="place",to=to,n=s.muster}) then return end
    elseif s.phase=="occupy" then
      local b=s.battle
      local n=integer(p.n,b.minimum,s.pos[b.from].armies-1) and p.n or b.minimum
      if not commit({kind="occupy",n=n}) then return end
    end
  end
  return true
end
-- Whisper protocol. The host assigns seats by exact name and accepts only the
-- next order. Each client runs the same rules locally. A pull retrieves up to
-- eight missing actions in order, even if the last push or the start was lost.
-- A returning guest needs a fresh explicit invite. Host reload ends the table.
-- LOST: how long everybody waits for a player who went quiet before the clock runs on.
-- HOSTLOST: how long the others wait for a table master who is in a fight or a loading screen.
local V,STALE,LOST,HOSTLOST=1,30,60,900
local function token()
  return string.format("%08d-%08d",math.random(1,99999999),math.random(1,99999999))
end
local function identifier(id)
  return type(id)=="string" and #id<=48 and id:match("^[%w_-]+$")
end
local function options(d,n,manual,turn,defense,seed,id)
  local c=config(d,n,seed)
  if not c or not identifier(id) or type(manual)~="boolean" or not integer(turn,1,600)
    or not integer(defense,1,60) then return end
  c.match,c.manualDefense,c.turnSeconds,c.defenseSeconds=id,manual,turn,defense
  return c
end
local orderFields={place={to=true,n=true},attack={from=true,to=true,n=true},defend={n=true},
  occupy={n=true},march={from=true,to=true,n=true},pass={},cpu={}}
local function order(a)
  if type(a)~="table" or type(a.kind)~="string" or not orderFields[a.kind] then return end
  local clean={kind=a.kind}
  for k,v in pairs(a) do
    if k~="kind" then
      if not orderFields[a.kind][k] or not integer(v,1,1000000) then return end
      clean[k]=v
    end
  end
  for k in pairs(orderFields[a.kind]) do
    if not clean[k] and not (a.kind=="attack" and k=="n") then return end
  end
  return clean
end

-- The host and a second seated player commit before either secret is opened.
-- A dropped packet retries the same offer. No witness means no battle roll.
local function battles(s,g,apply)
  local c=s.c
  local function needs(a)
    return F.needsProof(g.view(),a,function(i) return c.manualDefense and not g.cpu[i] end)
  end
  local function context(player,a,p)
    if not integer(p,2,c.count) then return end
    return F.context(c.match,s.seq+1,player,a,p)
  end
  function s.apply(row)
    if type(row)~="table" then return false end
    local player,a=row.seat,order(row.a)
    if row.control~=nil then
      return not s.pins and not s.offer and not row.a and not row.proof and s.control(player,row.control)
    end
    if not s.legal(a,player) then return false end
    if needs(a) then
      local proof=row.proof
      local ctx=type(proof)=="table" and context(player,a,proof.p)
      if not ctx or (s.pins and s.pins.ctx~=ctx) then return false end
      -- A returning client can verify older rolls without having observed the exchange.
      if s.seat~=1 and proof.p==s.seat and not s.pins and s.seq>=s.replay then return false end
      s.roll=F.verify(ctx,proof,s.pins or (s.offer and s.offer.proof))
      if not s.roll then return false end
    elseif row.proof or s.pins or s.offer then return false end
    local ok,why=apply(a,player)
    s.roll=nil
    if ok then
      g.rolling,s.pins,s.offer=false,nil,nil
      g.timedOut=row.auto==true and player or nil
    end
    return ok,why
  end
  function s.challenge()
    local r=s.offer
    if not r then return end
    local proof=r.proof
    if proof.g then
      s.toSeat(proof.p,"open",{base=s.seq,x=proof.x,g=proof.g})
    else
      s.toSeat(proof.p,"seal",{base=s.seq,h=proof.h,a=r.a,player=r.player})
    end
  end
  function s.request(a,player,auto)
    if not s.legal(a,player) then return false,"turn" end
    if not needs(a) then return s.commit({a=a,seat=player,auto=auto}) end
    local p=s.witness(player)
    if not p then return false,"witness" end
    local ctx=context(player,a,p)
    if not ctx then return false,"action" end
    local h,x=F.seal(ctx,1)
    if not h then return false,"proof" end
    s.offer={ctx=ctx,proof={p=p,h=h,x=x},a=a,player=player,auto=auto}
    g.rolling=true
    s.challenge()
    return true,"pending"
  end
  function s.witnessReply(d,p)
    local r=s.offer
    if not r or p~=r.proof.p or d.base~=s.seq or g.sleeping or s.paused then return end
    local proof=r.proof
    if d.op=="sealed" and F.validCommitment(d.g) and not proof.g then
      proof.g=d.g
      s.challenge()
    elseif d.op=="opened" and proof.g and F.check(r.ctx,p,proof.g,d.y) then
      proof.y=d.y
      if s.commit({a=r.a,seat=r.player,auto=r.auto,proof={p=p,x=proof.x,y=proof.y}}) then s.changed("move") end
    end
  end
  function s.contribute(d)
    if s.seat==0 or not s.started or d.base~=s.seq then return end
    if d.op=="seal" then
      local a=order(d.a)
      if not F.validCommitment(d.h) or not s.legal(a,d.player) or not needs(a) then return end
      local ctx=context(d.player,a,s.seat)
      if not ctx then return end
      if not s.pins then
        local seal,y=F.seal(ctx,s.seat)
        if not seal then return end
        s.pins={h=d.h,g=seal,y=y,ctx=ctx}
        g.rolling=true
        s.changed("ready")
      end
      if s.pins.ctx==ctx and s.pins.h==d.h then s.reply("sealed",{base=s.seq,g=s.pins.g}) end
    elseif d.op=="open" and s.pins and d.g==s.pins.g and F.check(s.pins.ctx,1,s.pins.h,d.x) then
      s.reply("opened",{base=s.seq,y=s.pins.y})
    end
  end
end

local states={hosting=true,playing=true,paused=true,rolling=true,blocked=true,finished=true}
local function hostSession(s,g)
  local c,now=s.c,s.now
  local missed,acted={},{}
  local function offline(r)
    return not r or not r.active or not s.peer(r.name) or now()-r.heard>=STALE
  end
  local function record(i) return s.peers[s.seats[i]] end
  function s.witness(prefer)
    if prefer and prefer>1 and prefer<=c.count and not offline(record(prefer)) then return prefer end
    for i=2,c.count do if not offline(record(i)) then return i end end
  end
  function s.state()
    if g.stopped then return "disconnected" end
    if s.finished then return "finished" end
    if not s.started then return "hosting" end
    if s.paused or g.sleeping then return "paused" end
    if s.offer then return offline(record(s.offer.proof.p)) and "blocked" or "rolling" end
    -- Allow an unavailable player one minute before resuming the turn clock.
    -- Never roll without another seated participant to witness the dice.
    for i=2,c.count do
      local r=record(i)
      if not g.cpu[i] and offline(r) and now()-(r.heard or r.sent)<LOST then return "blocked" end
    end
    if not s.witness() then return "blocked" end
    return "playing"
  end
  function s.describe(out)
    for i=0,c.count do
      local r=record(i)
      if r then
        out[i]={name=r.name,active=r.active or false,offline=offline(r),expires=r.expires,cpu=g.cpu[i]}
      end
    end
  end
  function s.toSeat(i,op,data)
    local r=record(i)
    if r and r.active then return s.send(r.name,r.id,op,data) end
  end
  local function snapshot(d)
    s.serial=(s.serial or 0)+1
    d.total,d.state,d.time,d.serial=s.seq,s.state(),s.seconds(),s.serial
    return d
  end
  local function batch(r,from)
    if not r.active or from>s.seq then return end
    local list={}
    for i=from+1,math.min(from+8,s.seq) do list[#list+1]=s.log[i] end
    return s.toSeat(r.seat,"log",snapshot({base=from,list=list}))
  end
  -- Somebody at the table still waits for the last moves: the computers' armies hold on
  -- for a moment (an addon may only send about one message a second).
  function g.behind()
    for _,r in pairs(s.peers) do
      if r.active and now()-(r.heard or 0)<STALE and s.seq-(r.base or 0)>3 then return true end
    end
    return false
  end
  function s.announce()
    for _,r in pairs(s.peers) do batch(r,s.seq) end
  end
  function s.commit(row)
    local ok,why=s.apply(row)
    if not ok then return false,why end
    s.seq=s.seq+1
    s.log[s.seq]=row
    s.finished=g.view().phase=="finished"
    if not row.auto and row.a and row.a.kind~="cpu" and row.a.kind~="defend" then
      acted[row.seat],missed[row.seat]=true,nil
      if row.a.kind=="march" or row.a.kind=="pass" then acted[row.seat]=nil end
    end
    -- A push starts where that player last said they were, so one that never left the
    -- queue (a newer one took its place) costs no question and no answer.
    for _,r in pairs(s.peers) do batch(r,math.max(r.base or 0,s.seq-3,0)) end
    return true
  end
  function s.submit(a,player,auto)
    a=order(a)
    if not a or s.blocked() or g.stopped then return false,"action" end
    return s.request(a,player,auto)
  end
  function s.reclaim(i)
    if i==0 or not g.cpu[i] or not s.started or s.offer or s.finished or g.view().phase=="battle" then return false end
    if not s.commit({seat=i,control=false}) then return false end
    missed[i],acted[i]=nil,nil
    s.changed("sync")
    return true
  end
  function s.hostMessage(d,name)
    local r=s.peers[name]
    if not r or d.id~=r.id then return end
    if d.op=="join" and (r.active or now()<r.expires) then
      r.active,r.heard=true,now()
      if not s.started then
        s.started=true
        for i=2,c.count do if offline(record(i)) then s.started=false end end
      end
      s.toSeat(r.seat,"start",snapshot({}))
      if s.started then
        for other,t in pairs(s.peers) do if other~=name then batch(t,s.seq) end end
      end
      s.changed("ready")
    elseif d.op=="leave" then
      r.active,r.expires,r.heard=false,0,now()
      s.changed("ready")
    elseif r.active and integer(d.base,0,s.seq) then
      r.heard,r.base=now(),d.base
      if d.op=="pull" then batch(r,d.base)
      elseif d.op=="play" and r.seat>1 then
        if d.base<s.seq then batch(r,d.base)
        elseif s.offer then s.challenge()
        elseif g.cpu[r.seat] or type(d.a)~="table" or d.a.kind=="cpu" or not s.submit(d.a,r.seat) then
          s.toSeat(r.seat,"reject",{base=s.seq})
        else s.changed(g.rolling and "ready" or "move") end
      elseif d.op=="reclaim" and r.seat>1 and d.base==s.seq then s.reclaim(r.seat)
      elseif d.op=="sealed" or d.op=="opened" then s.witnessReply(d,r.seat) end
    end
  end
  function s.advance(dt)
    if s.blocked() then return end
    if not g.elapsed(dt) then return end
    local before,player=g.view(),s.actor()
    local function commit(a)
      local ok=s.submit(a,player,true)
      if ok then s.changed(g.rolling and "ready" or "move") end
      return ok
    end
    if not mandatory(before,{},commit) or before.phase=="battle" then return end
    if not s.finished and g.view().phase=="attack" and not commit({kind="pass"}) then return end
    if not acted[player] then missed[player]=(missed[player] or 0)+1 end
    acted[player]=nil
    if not s.finished and (missed[player] or 0)>=2 and s.commit({seat=player,control=true}) then
      s.changed("sync")
    end
  end
end

local function guestSession(s,g)
  s.remote="hosting"
  function s.reply(op,data) return s.send(s.owner,s.id,op,data) end
  function s.state()
    if g.stopped then return "disconnected" end
    if not s.started then return "waiting" end
    if s.syncing then return "syncing" end
    if s.now()-s.heard>=STALE or not s.peer(s.owner) then return "blocked" end
    if g.rolling then return "rolling" end
    if s.pending then return "waiting" end
    return s.remote
  end
  function s.submit(a,player)
    a=order(a)
    if player~=s.seat or s.seat==0 or not s.legal(a,player) or s.blocked() then return false,"turn" end
    s.pending=a
    if s.reply("play",{base=s.seq,a=a}) then return true,"pending" end
    s.pending=nil
    return false,"connection"
  end
  function s.reclaim()
    if not s.started or not g.cpu[s.seat] or s.syncing or g.stopped then return false end
    return s.reply("reclaim",{base=s.seq})
  end
  function s.resync()
    if not s.started then return s.reply("join") end
    return s.reply("pull",{base=s.seq})
  end
  function s.fail(reason)
    s.failed,g.stopped,g.disconnected=true,true,reason
    s.changed("ready")
  end
  function s.guestMessage(d)
    if d.op=="end" then return s.fail("closed") end
    if d.op=="seal" or d.op=="open" then
      s.contribute(d)
      return
    end
    if d.op=="reject" and d.base==s.seq and not s.pins then
      s.pending,s.heard=nil,s.now()
      s.changed("reject")
      return
    end
    if not states[d.state] or not integer(d.total,s.seq,1000000) or not integer(d.time,0,600)
      or not integer(d.serial,1,100000000) or (s.serial and d.serial<=s.serial) then return end
    -- A newer push can displace an older one in Comm's queue. Ask immediately
    -- instead of spending the defender's short decision window on a gap.
    if d.op=="log" and s.started and integer(d.base,s.seq+1,d.total) then
      if not s.asked or s.now()-s.asked>=1 then
        s.asked,s.syncing=s.now(),true
        s.resync()
        s.changed("ready")
      end
      return
    end
    local old=s.state()
    local reason
    if d.op=="start" and not s.started then
      s.started,s.replay=true,d.total
      reason="ready"
    elseif d.op=="log" and s.started and integer(d.base,0,s.seq) and type(d.list)=="table"
      and #d.list<=math.min(8,d.total-d.base) then
      if #d.list>0 and d.base+#d.list<=s.seq then return end
      for i=1+s.seq-d.base,#d.list do
        if not s.apply(d.list[i]) then return s.fail("invalid") end
        s.seq=s.seq+1
        s.pending=nil
        reason="move"
      end
      -- tells the table master how far this player is (every other move, and when it is their turn)
      if s.seq-(s.got or 0)>=2 or #d.list>0 and s.actor()==s.seat then s.got=s.seq; s.reply("got",{base=s.seq}) end
    else return end
    s.heard,s.remote,s.serial=s.now(),d.state,d.serial
    s.syncing=d.total>s.seq
    if s.syncing then s.resync() else s.reset(d.time) end
    if reason or old~=s.state() then s.changed(reason or "ready") end
  end
  function s.advance(dt)
    local quiet=s.now()-s.heard
    if quiet>=HOSTLOST then return s.fail("timeout") end
    if not g.sleeping and not s.blocked() then g.elapsed(dt) end -- display estimate only
  end
  function s.retry()
    if s.pending and s.now()-s.heard<STALE and not g.rolling and not s.syncing then
      return s.reply("play",{base=s.seq,a=s.pending})
    end
    return s.resync()
  end
end

-- io.ready returns the current guild only while messaging and games are allowed.
-- No names are serialized, not even to watchers. A seat is bound to the exact
-- authenticated whisper sender for this one invitation.
function T.endpoint(io)
  local node={}
  local session,inv,lastInvite
  local function ready()
    local guild,why=io.ready()
    if not guild then return nil,why or "off" end
    if session and session.guild~=guild then return nil,"guild" end
    return guild
  end
  function node.available()
    local guild,why=ready()
    if not F then return false,"off" end
    return guild~=nil,why
  end
  local function peer(name)
    return type(name)=="string" and #name>0 and #name<=64 and ready() and io.member(name)
  end
  local function send(name,id,op,fields)
    if not peer(name) then return false end
    local d=fields or {}
    d.v,d.id,d.op=V,id,op
    return io.send(name,d)
  end
  local function changed(reason)
    if io.changed then io.changed(node.game,reason) end
  end
  local function setup(c,seat)
    if not c or not F then return false,"options" end
    local s={guild=ready(),c=c,peers={},seats={},log={},seq=0,elapsed=0,seat=seat,heard=io.now(),
      now=io.now,send=send,peer=peer,changed=changed}
    local g,apply=build(c,seat,s,c.manualDefense)
    if not g then return false,apply end
    battles(s,g,apply)
    if seat==1 then hostSession(s,g) else guestSession(s,g) end
    function s.blocked()
      return session~=s or not ready() or s.state()~="playing"
    end
    function g.pump(dt)
      if session~=s or g.stopped or type(dt)~="number" or dt~=dt or dt<0 then return end
      if not ready() then node.cancelQueued();return end
      s.advance(dt)
      if g.stopped then return end
      s.elapsed=s.elapsed+dt
      if s.elapsed>=6 then
        s.elapsed=0
        if seat~=1 then s.retry()
        elseif s.offer and not s.paused and not g.sleeping then s.challenge() end
      end
      local state=s.state()
      if state~=s.lastState then
        s.lastState=state
        changed("ready")
      end
    end
    session,node.game=s,g
    g.leave=function() if session==s then node.leave() end end
    return true
  end
  function node.pump(dt)
    if node.game then node.game.pump(dt)
    elseif inv and not node.pending() then changed("invite") end
  end
  function node.members()
    local out={}
    if node.available() and io.members then
      for _,name in ipairs(io.members()) do if peer(name) then out[#out+1]=name end end
    end
    return out
  end
  function node.status()
    local s=session
    local z={state="idle",seats={}}
    if not s then return z end
    z.state,z.host,z.pending,z.paused=s.state(),s.owner,s.pending~=nil,s.paused or s.remote=="paused"
    z.count,z.manualDefense,z.turnSeconds,z.defenseSeconds=s.c.count,s.c.manualDefense,s.c.turnSeconds,s.c.defenseSeconds
    for i=1,#s.c.races do
      z.seats[i]={active=i==1 or i==s.seat or (s.started and z.state~="hosting") or false,cpu=node.game.cpu[i]}
    end
    if s.describe then s.describe(z.seats) end
    return z
  end
  function node.resync()
    if not session or not ready() or node.game.stopped then return false end
    if session.resync then return session.resync() end
    session.announce()
    return true
  end
  function node.reclaim()
    return session and ready() and not node.game.stopped and session.reclaim(session.seat) or false
  end
  function node.pause(on)
    local s=session
    if not s or s.seat~=1 or not ready() or type(on)~="boolean" or s.finished then return false end
    s.paused=on
    s.announce()
    changed("ready")
    return true
  end
  function node.host(d,players,manual,turn,defense)
    if session or not node.available() then return nil,"busy" end
    local c=options(d,players,manual==true,turn or 90,defense or 5,math.random(1,1000000),token())
    local ok,why=setup(c,1)
    if not ok then return nil,why end
    inv=nil
    return node.game
  end
  function node.invite(name,seat)
    local s=session
    if not s or s.seat~=1 or s.finished or not peer(name) or (seat~=0 and not integer(seat,2,s.c.count)) then return false end
    local occupant=s.seats[seat]
    local old=s.peers[occupant]
    if occupant and occupant~=name and ((s.started and seat~=0) or old.active or io.now()<old.expires) then return false end
    if s.peers[name] and s.peers[name].seat~=seat then return false end
    local id=token()
    local r={id=id,name=name,seat=seat,sent=io.now(),expires=io.now()+60}
    if occupant then s.peers[occupant]=nil end
    s.seats[seat],s.peers[name]=name,r
    if send(name,id,"invite",{seat=seat,c=s.c}) then return true end
    s.seats[seat],s.peers[name]=occupant,nil
    if old then s.peers[occupant]=old end
    return false
  end
  function node.pending()
    if inv and (io.now()>=inv.expires or ready()~=inv.guild or not peer(inv.name)) then inv=nil end
    if inv then
      local c=inv.c
      local copy=options(c,c.count,c.manualDefense,c.turnSeconds,c.defenseSeconds,c.seed,c.match)
      copy.id,copy.expires=inv.id,inv.expires
      return inv.name,inv.seat,copy
    end
  end
  function node.decline()
    inv=nil
  end
  function node.accept()
    if session or not node.pending() then return nil,"invite" end
    local ok,why=setup(inv.c,inv.seat)
    if not ok then return nil,why end
    session.owner,session.id,session.syncing=inv.name,inv.id,true
    inv=nil
    session.reply("join")
    return node.game
  end
  function node.cancelQueued()
    if io.cancel then io.cancel() end
  end
  function node.leave()
    local s=session
    if not s then return end
    node.cancelQueued()
    node.game.stopped=true
    if s.seat==1 then
      for name,r in pairs(s.peers) do send(name,r.id,"end") end
    else send(s.owner,s.id,"leave") end
    session,node.game=nil,nil
  end
  function node.disable()
    node.cancelQueued()
    if node.game then node.game.stopped=true end
    session,node.game,inv=nil,nil,nil
  end
  function node.receive(d,name,channel)
    if channel~="WHISPER" or type(d)~="table" or d.v~=V or not identifier(d.id) or not peer(name) then return end
    if not session then
      if d.op=="end" and inv and inv.name==name and inv.id==d.id then inv=nil;changed("invite");return end
      if d.op~="invite" or d.id==lastInvite or type(d.c)~="table" or not F then return end
      if node.pending() and inv.name~=name then return end
      local w=d.c
      local c=options(w,w.count,w.manualDefense,w.turnSeconds,w.defenseSeconds,w.seed,w.match)
      if not c or d.seat==1 or not integer(d.seat,0,c.count) or not build(c,d.seat,nil,c.manualDefense) then return end
      lastInvite=d.id
      inv={name=name,seat=d.seat,c=c,id=d.id,guild=ready(),expires=io.now()+60}
      changed("invite")
    elseif session.seat==1 then session.hostMessage(d,name)
    elseif name==session.owner and d.id==session.id and not session.failed then session.guestMessage(d) end
  end
  return node
end
