-- The news board (posts with pins and read tracking) and the guild timeline
-- (first kills, milestones, joins, posts) built from records everyone shares.
local _, HSQ = ...
local News = HSQ:NewModule("News")
local Ledger, Util, L = HSQ.Ledger, HSQ.Util, HSQ.L

Ledger:RegisterKind("news", {
  right = "news.post",
  validate = function(d)
    if type(d) ~= "table" or type(d.id) ~= "string" or #d.id > 40 then return false end
    if d.deleted then return true end
    -- (created is sorted on by every reader: it has to be a real time)
    if d.created ~= nil and not (type(d.created) == "number" and d.created == d.created and d.created >= 0 and d.created < 1e11) then
      return false
    end
    return type(d.title) == "string" and #d.title <= 80 and type(d.body) == "string" and #d.body <= 1200
  end,
})

-- Posts, pinned first, then newest first.
function News:Posts()
  local out = {}
  for _, e in pairs(Ledger:Latest("news", "id")) do
    if not e.d.deleted then
      local d = Util.DeepCopy(e.d)
      -- When it was first posted: never anything but a time, and never later
      -- than the record itself (a record kept from before this was checked on
      -- arrival must not break the list, or sit on top of it for ever).
      local created = d.created
      if type(created) ~= "number" or created ~= created or created > e.t then created = e.t end
      d.created = created
      -- a chain started before surnames were kept names its author by the first
      -- name only: shown as the member's full name, so one person is one name
      local author = HSQ.Ledger.Author(e.c)
      local M = HSQ.Members
      d.t, d.author = created, (M and M.Resolve and author and M:Resolve(author)) or author
      d.edited = e.t
      out[#out + 1] = d
    end
  end
  table.sort(out, function(a, b)
    if (a.pinned and true or false) ~= (b.pinned and true or false) then return a.pinned and true or false end
    return (a.t or 0) > (b.t or 0)
  end)
  return out
end

function News:Save(post)
  post.id = post.id or Util.NewId("n")
  post.created = post.created or Util.Now()
  return Ledger:Add("news", post)
end

function News:Delete(id) return Ledger:Add("news", { id = id, deleted = true }) end

function News:IsRead(post)
  local read = HSQ.DB.char.newsRead or {}
  return (read[post.id] or 0) >= (post.edited or 0)
end

function News:MarkRead(post)
  HSQ.DB.char.newsRead = HSQ.DB.char.newsRead or {}
  HSQ.DB.char.newsRead[post.id] = Util.Now()
  HSQ:Fire("NEWS_READ")
end

function News:UnreadCount()
  local n = 0
  for _, p in ipairs(self:Posts()) do if not self:IsRead(p) then n = n + 1 end end
  return n
end

-- The guild timeline: newest first.
function News:Timeline()
  local out = {}
  for _, p in ipairs(self:Posts()) do out[#out + 1] = { t = p.t, text = string.format(L["News: %s"], p.title), kind = "news" } end
  for _, t in ipairs(HSQ.Teams:All()) do
    for _, p in pairs(HSQ.Raids:Progress(t.id)) do
      out[#out + 1] = { t = p.first, text = string.format(L["First kill: %s (%s)"], p.name or "?", t.name), kind = "kill" }
    end
  end
  for _, e in ipairs(HSQ.History:Events()) do
    if e.k == "join" or e.k == "level" then out[#out + 1] = { t = e.t, text = HSQ.History.Describe(e), kind = e.k, name = e.n } end
  end
  -- milestones this client saw (levels and first kills are listed above already)
  local Milestones = HSQ.Milestones
  if Milestones and Milestones.Feed then
    for _, m in ipairs(Milestones:Feed()) do
      if m.kind ~= "level" and m.kind ~= "kill" then out[#out + 1] = { t = m.t, text = m.text, kind = "milestone", what = m.kind, name = m.name } end
    end
  end
  table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
  return out
end
