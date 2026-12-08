-- 32-bit unsigned bit operations. Uses the game's `bit` library when present,
-- and a pure-Lua version otherwise (used by the offline tests).
local _, HSQ = ...
local Bit = {}
HSQ.Bit = Bit

local MOD = 4294967296 -- 2^32
local floor = math.floor
local native = _G.bit

if native and native.band then
  local band, bor, bxor, lshift, rshift = native.band, native.bor, native.bxor, native.lshift, native.rshift
  function Bit.band(a, b) return band(a, b) % MOD end
  function Bit.bor(a, b) return bor(a, b) % MOD end
  function Bit.bxor(a, b) return bxor(a, b) % MOD end
  function Bit.lshift(a, n) return lshift(a, n) % MOD end
  function Bit.rshift(a, n) return rshift(a % MOD, n) % MOD end
  Bit.native = true
else
  -- Lookup tables for 4-bit pieces, index a * 16 + b.
  local AND, OR, XOR = {}, {}, {}
  for a = 0, 15 do
    for b = 0, 15 do
      local r_and, r_or, r_xor, m = 0, 0, 0, 1
      local x, y = a, b
      for _ = 1, 4 do
        local bx, by = x % 2, y % 2
        if bx == 1 and by == 1 then r_and = r_and + m end
        if bx == 1 or by == 1 then r_or = r_or + m end
        if bx ~= by then r_xor = r_xor + m end
        x, y, m = (x - bx) / 2, (y - by) / 2, m * 2
      end
      AND[a * 16 + b], OR[a * 16 + b], XOR[a * 16 + b] = r_and, r_or, r_xor
    end
  end
  local function op(tbl, a, b)
    a, b = a % MOD, b % MOD
    local r, m = 0, 1
    for _ = 1, 8 do
      local na, nb = a % 16, b % 16
      r = r + tbl[na * 16 + nb] * m
      a, b, m = (a - na) / 16, (b - nb) / 16, m * 16
    end
    return r
  end
  function Bit.band(a, b) return op(AND, a, b) end
  function Bit.bor(a, b) return op(OR, a, b) end
  function Bit.bxor(a, b) return op(XOR, a, b) end
  function Bit.lshift(a, n) return (a * 2 ^ n) % MOD end
  function Bit.rshift(a, n) return floor((a % MOD) / 2 ^ n) end
  Bit.native = false
end

function Bit.bnot(a) return MOD - 1 - (a % MOD) end

-- Rotate right by n (1..31).
function Bit.rrotate(a, n)
  a = a % MOD
  return (Bit.rshift(a, n) + Bit.lshift(a, 32 - n)) % MOD
end
