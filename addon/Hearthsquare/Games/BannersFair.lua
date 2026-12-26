-- Banners over Azeroth: dice nobody can fake. For every battle between players the
-- table master and one more player each promise a secret (its hash) before either is
-- shown; the dice come out of both. The table (Games/BannersTable.lua) keeps the
-- promises across resends and checks who sent them.
local _, HSQ = ...
local sha = HSQ.Hash.SHA256
local Fair = {}
local SHORT = 32 -- letters of a promise and of a secret (128 bits): a battle fits single messages
HSQ.BannersFair = Fair

local function int(n, lo, hi)
  return type(n)=="number" and n>=lo and n<=hi and n%1==0
end

function Fair.validCommitment(value)
  return type(value)=="string" and #value==SHORT and value:match("^[0-9a-f]+$")~=nil
end

-- Use the shared match identifier, never a sender name or invitation token.
-- Sequence is the action log index, independent of the engine's internal steps.
local fields = {attack={from=true,to=true,n=true},defend={n=true},cpu={},deal={}}
function Fair.context(id, seq, player, a, guest)
  if type(id)~="string" or #id<1 or #id>96 or not id:match("^[%w_:.%-]+$")
    or not int(seq,0,1000000) or not int(player,1,4) or not int(guest,2,4)
    or type(a)~="table" or not fields[a.kind] then return end
  for k in pairs(a) do
    if k~="kind" and not fields[a.kind][k] then return end
  end
  if a.kind=="attack" and (not int(a.from,1,1000000) or not int(a.to,1,1000000)
    or a.from==a.to) then return end
  if (a.n~=nil or a.kind=="defend") and not int(a.n,1,3) then return end
  return string.format("BF1|%d|%s|%s|%d|%d|%d|%d|%d",guest,a.kind,id,seq,player,
    a.from or 0,a.to or 0,a.n or 0)
end

-- A CPU attack only declares a battle. A human attack rolls immediately
-- except when the defender has explicitly chosen manual defense.
function Fair.needsProof(s, a, manualForSeat)
  if type(s)~="table" or type(a)~="table" then return false end
  if s.phase=="battle" then return a.kind=="defend" or a.kind=="cpu" end
  if s.phase~="attack" or a.kind~="attack" then return false end
  local target = s.pos and s.pos[a.to]
  if not target then return false end
  return not (target.owner>0 and manualForSeat and manualForSeat(target.owner))
end

local function guestSeat(ctx)
  if type(ctx)~="string" or #ctx>160 then return end
  local guest, kind = ctx:match("^BF1|([234])|(%a+)|[%w_:.%-]+|%d+|[1234]|%d+|%d+|[0-3]$")
  if fields[kind] then return tonumber(guest) end
end
local function promise(ctx, seat, secret)
  return sha("Banners.promise|"..ctx.."|"..seat.."|"..secret):sub(1,SHORT)
end

-- Like Game Hall's sealed dice, use only local randomness. Neither the
-- predictable board seed nor any account or character details are inputs.
-- The client RNG is not a guaranteed cryptographic entropy source.
local counter = 0
function Fair.seal(ctx, seat)
  local guest = guestSeat(ctx)
  if not guest or (seat~=1 and seat~=guest) then return end
  counter = counter+1
  local pieces = {}
  for i=1,16 do pieces[i]=string.format("%04x",math.random(0,65535)) end
  local tick = _G.GetTimePreciseSec and _G.GetTimePreciseSec() or 0
  local secret = sha(table.concat({"Banners.nonce",ctx,seat,counter,tick,table.concat(pieces)},"|")):sub(1,SHORT)
  return promise(ctx,seat,secret),secret
end

function Fair.check(ctx, seat, commitment, secret)
  local guest = guestSeat(ctx)
  return guest~=nil and (seat==1 or seat==guest)
    and Fair.validCommitment(commitment) and Fair.validCommitment(secret)
    and promise(ctx,seat,secret)==commitment
end

-- A proof in a replay validates both openings. A live participant can
-- additionally check them against its first observed pair of promises.
-- Replaying the same proof produces the same draws, never fresh randomness.
local proofFields = {p=true,h=true,g=true,x=true,y=true}
function Fair.verify(ctx, proof, pins)
  local guest = guestSeat(ctx)
  if not guest or type(proof)~="table" or proof.p~=guest or proof.x==proof.y then return end
  for k in pairs(proof) do if not proofFields[k] then return end end
  -- (an order on its way carries the two secrets only: the promises follow from them)
  local h = Fair.validCommitment(proof.x) and promise(ctx,1,proof.x)
  local g = Fair.validCommitment(proof.y) and promise(ctx,guest,proof.y)
  if not h or not g or (proof.h or h)~=h or (proof.g or g)~=g then return end
  if pins~=nil and (type(pins)~="table" or pins.h~=h or pins.g~=g) then return end

  -- Hash independent domains for the promises and draws. Use rejection
  -- sampling rather than rounding a byte to a face. One block normally
  -- supplies all six dice. The closure captures no mutable packet data.
  local key = "Banners.draw|"..ctx.."|"..proof.x.."|"..proof.y.."|"
  local deal = ctx:match("^BF1|[234]|deal|")~=nil
  local block, index, digest, draws = 0,1,"",0
  return function(lo,hi)
    if lo~=1 or not int(hi,1,deal and 43 or 6) or (not deal and hi~=6)
      or draws>=(deal and 45 or 6) then return end
    draws = draws+1
    local limit = 256-256%hi
    repeat
      if index>#digest then
        block = block+1
        digest, index = sha(key..block),1
      end
      local value = tonumber(digest:sub(index,index+1),16)
      index = index+2
      if value<limit then return 1+value%hi end
    until false
  end
end
