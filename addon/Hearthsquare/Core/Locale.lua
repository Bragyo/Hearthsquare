-- Every piece of text goes through HSQ.L. English text is the key, so a missing
-- translation simply shows English. Other languages add tables with HSQ:AddLocale.
local _, HSQ = ...

local L = setmetatable({}, { __index = function(_, key) return key end })
HSQ.L = L
HSQ.locale = (GetLocale and GetLocale()) or "enUS"

function HSQ:AddLocale(code, strings)
  if code ~= self.locale then return end
  for key, text in pairs(strings) do rawset(L, key, text) end
end
