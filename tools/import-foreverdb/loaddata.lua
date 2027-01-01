-- Runs one data file of the ForeverDB.net Companion (Data/*.lua) and gives back
-- its namespace. The file runs in an environment with nothing but pairs and
-- tonumber, so nothing in it can reach this PC. Since 0.97 most files carry their
-- rows as one text that is unpacked on first use (their lazyData): that text runs
-- at once here, in the same closed environment.
return function(src, ns)
  ns = ns or {}
  local env = { pairs = pairs, tonumber = tonumber }
  local function lazy(_, _, text)
    local inner = assert(loadstring(text, "=" .. src))
    setfenv(inner, env)
    inner("ForeverDB", ns)
  end
  env.rawget = function(t, k) if k == "lazyData" then return lazy end return nil end
  local chunk = assert(loadfile(src))
  setfenv(chunk, env)
  chunk("ForeverDB", ns)
  return ns
end
