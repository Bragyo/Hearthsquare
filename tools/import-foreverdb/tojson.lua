-- Reads one data file of the ForeverDB.net Companion (Data/*.lua) and writes
-- what it puts into its namespace as JSON, for import scripts in Node. The file
-- is data only; it runs in an environment with nothing but pairs and tonumber
-- (since 0.92.7 Rares.lua unpacks its own short rows with them), so nothing in it
-- can reach this PC. Never use this on a code file (docs/DATA_SOURCES.md).
--   lua5.1 tojson.lua <Data/X.lua> <out.json> [key ...]
-- With keys, only those fields of the namespace are written.
local src, out = arg[1], arg[2]
local keys = {}
for i = 3, #arg do keys[#keys + 1] = arg[i] end

local chunk = assert(loadfile(src))
setfenv(chunk, { pairs = pairs, tonumber = tonumber })
local ns = {}
chunk("ForeverDB", ns)

local buf, n = {}, 0
local function put(s) n = n + 1; buf[n] = s end

local function str(s)
  put('"' .. s:gsub('[%c"\\]', function(c)
    if c == '"' then return '\\"' elseif c == "\\" then return "\\\\" end
    return string.format("\\u%04x", c:byte())
  end) .. '"')
end

local function isArray(t)
  local count = 0
  for k in pairs(t) do
    if type(k) ~= "number" or k < 1 or k ~= math.floor(k) then return false end
    count = count + 1
  end
  return count == #t
end

local function enc(v, depth)
  assert(depth < 40, "too deep")
  local t = type(v)
  if t == "table" then
    if next(v) == nil then put("{}") return end
    if isArray(v) then
      put("[")
      for i = 1, #v do if i > 1 then put(",") end enc(v[i], depth + 1) end
      put("]")
    else
      put("{")
      local first = true
      local ks = {}
      for k in pairs(v) do ks[#ks + 1] = k end
      table.sort(ks, function(a, b) return tostring(a) < tostring(b) end)
      for _, k in ipairs(ks) do
        local val = v[k]
        if type(val) ~= "function" and type(val) ~= "userdata" then
          if not first then put(",") end
          first = false
          str(tostring(k)); put(":"); enc(val, depth + 1)
        end
      end
      put("}")
    end
  elseif t == "string" then str(v)
  elseif t == "number" then
    if v ~= v or v == math.huge or v == -math.huge then put("null")
    elseif v == math.floor(v) and math.abs(v) < 1e15 then put(string.format("%d", v))
    else put(string.format("%.10g", v)) end
  elseif t == "boolean" then put(v and "true" or "false")
  else put("null") end
end

local root = ns
if #keys > 0 then
  root = {}
  for _, k in ipairs(keys) do root[k] = ns[k] end
end
enc(root, 0)
local f = assert(io.open(out, "wb"))
f:write(table.concat(buf))
f:close()
