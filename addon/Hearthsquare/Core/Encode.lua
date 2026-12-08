-- Encoding helpers: our own compact serializer (canonical, so the same data
-- always gives the same text, which hashing needs), Base64, and compression
-- through the game's built-in C_EncodingUtil when it's available.
local _, HSQ = ...
local Encode = {}
HSQ.Encode = Encode

local Util = HSQ.Util
local byte, char, sub, fmt, find = string.byte, string.char, string.sub, string.format, string.find
local concat, floor = table.concat, math.floor

---------------------------------------------------------------------------
-- Serializer
--   nil "_"   true "T"   false "F"
--   integer "i<digits>;"   other number "d<%.17g>;"
--   string "s<length>:<bytes>"
--   table "{" key value key value ... "}"  (keys in a fixed order)
---------------------------------------------------------------------------
local MAX_DEPTH = 24

local function isInteger(n)
  return n == floor(n) and n > -2 ^ 53 and n < 2 ^ 53
end

local function write(v, out, depth)
  local t = type(v)
  if t == "nil" then
    out[#out + 1] = "_"
  elseif t == "boolean" then
    out[#out + 1] = v and "T" or "F"
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then error("cannot serialize NaN or infinity") end
    if isInteger(v) then out[#out + 1] = "i" .. fmt("%.0f", v) .. ";"
    else out[#out + 1] = "d" .. fmt("%.17g", v) .. ";" end
  elseif t == "string" then
    out[#out + 1] = "s" .. #v .. ":" .. v
  elseif t == "table" then
    if depth >= MAX_DEPTH then error("table nested too deeply") end
    out[#out + 1] = "{"
    for _, k in ipairs(Util.SortedKeys(v)) do
      write(k, out, depth + 1)
      write(v[k], out, depth + 1)
    end
    out[#out + 1] = "}"
  else
    error("cannot serialize a " .. t)
  end
end

function Encode.Serialize(v)
  local out = {}
  write(v, out, 0)
  return concat(out)
end

-- Reading is careful: the text may come from another player.
local function read(s, pos, depth)
  local c = sub(s, pos, pos)
  if c == "_" then return nil, pos + 1
  elseif c == "T" then return true, pos + 1
  elseif c == "F" then return false, pos + 1
  elseif c == "i" or c == "d" then
    local stop = find(s, ";", pos + 1, true)
    if not stop then error("bad number") end
    local n = tonumber(sub(s, pos + 1, stop - 1))
    if not n then error("bad number") end
    return n, stop + 1
  elseif c == "s" then
    local colon = find(s, ":", pos + 1, true)
    if not colon then error("bad string") end
    local len = tonumber(sub(s, pos + 1, colon - 1))
    if not len or len < 0 or colon + len > #s then error("bad string length") end
    return sub(s, colon + 1, colon + len), colon + len + 1
  elseif c == "{" then
    if depth >= MAX_DEPTH then error("table nested too deeply") end
    local t = {}
    pos = pos + 1
    while true do
      if pos > #s then error("unterminated table") end
      if sub(s, pos, pos) == "}" then return t, pos + 1 end
      local k, v
      k, pos = read(s, pos, depth + 1)
      if k == nil then error("nil table key") end
      v, pos = read(s, pos, depth + 1)
      t[k] = v
    end
  end
  error("unexpected character at " .. pos)
end

-- Returns the value, or nil plus an error message.
function Encode.Deserialize(s)
  if type(s) ~= "string" or s == "" then return nil, "empty" end
  local ok, value, pos = pcall(read, s, 1, 0)
  if not ok then return nil, value end
  if pos ~= #s + 1 then return nil, "trailing data" end
  return value
end

---------------------------------------------------------------------------
-- Base64 (standard alphabet, with padding). Addon messages travel as plain
-- printable text this way.
---------------------------------------------------------------------------
local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
local ENC, DEC = {}, {}
for i = 1, 64 do
  local ch = sub(ALPHABET, i, i)
  ENC[i - 1] = ch
  DEC[byte(ch)] = i - 1
end

function Encode.ToBase64(s)
  local out = {}
  for i = 1, #s, 3 do
    local a, b, c = byte(s, i, i + 2)
    local n = a * 65536 + (b or 0) * 256 + (c or 0)
    local c1 = floor(n / 262144) % 64
    local c2 = floor(n / 4096) % 64
    local c3 = floor(n / 64) % 64
    local c4 = n % 64
    out[#out + 1] = ENC[c1] .. ENC[c2] .. (b and ENC[c3] or "=") .. (c and ENC[c4] or "=")
  end
  return concat(out)
end

function Encode.FromBase64(s)
  if #s % 4 ~= 0 then return nil end
  local out = {}
  for i = 1, #s, 4 do
    local a, b, c, d = byte(s, i, i + 3)
    local na, nb = DEC[a], DEC[b]
    if not na or not nb then return nil end
    local nc = (c == 61) and 0 or DEC[c]
    local nd = (d == 61) and 0 or DEC[d]
    if not nc or not nd then return nil end
    local n = ((na * 64 + nb) * 64 + nc) * 64 + nd
    local x, y, z = floor(n / 65536) % 256, floor(n / 256) % 256, n % 256
    if c == 61 then out[#out + 1] = char(x)
    elseif d == 61 then out[#out + 1] = char(x, y)
    else out[#out + 1] = char(x, y, z) end
  end
  return concat(out)
end

---------------------------------------------------------------------------
-- Compression via the game (C_EncodingUtil). Falls back to "no compression"
-- when unavailable, so everything still works, just bigger.
---------------------------------------------------------------------------
local EU = _G.C_EncodingUtil
local DEFLATE = _G.Enum and _G.Enum.CompressionMethod and _G.Enum.CompressionMethod.Deflate

function Encode.Compress(s)
  if EU and EU.CompressString then
    local ok, out = pcall(EU.CompressString, s, DEFLATE)
    if ok and type(out) == "string" and #out < #s then return out, true end
  end
  return s, false
end

local MAX_INFLATED = 512 * 1024
function Encode.Decompress(s)
  if not (EU and EU.DecompressString) then return nil end
  local ok, out = pcall(EU.DecompressString, s, DEFLATE)
  if ok and type(out) == "string" and #out <= MAX_INFLATED then return out end
  return nil
end
