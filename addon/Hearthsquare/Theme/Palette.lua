-- Color math for themes (pure functions, tested offline).
-- Colors are { r, g, b } with values 0-1.
local _, HSQ = ...
local Palette = {}
HSQ.Palette = Palette

local function channel(c)
  if c <= 0.03928 then return c / 12.92 end
  return ((c + 0.055) / 1.055) ^ 2.4
end

-- Relative luminance (WCAG definition).
function Palette.Luminance(c)
  return 0.2126 * channel(c[1]) + 0.7152 * channel(c[2]) + 0.0722 * channel(c[3])
end

-- Contrast ratio between two colors, 1 (none) to 21 (black on white).
function Palette.Contrast(a, b)
  local la, lb = Palette.Luminance(a), Palette.Luminance(b)
  if la < lb then la, lb = lb, la end
  return (la + 0.05) / (lb + 0.05)
end

function Palette.Mix(a, b, t)
  return { a[1] + (b[1] - a[1]) * t, a[2] + (b[2] - a[2]) * t, a[3] + (b[3] - a[3]) * t }
end

local WHITE, BLACK = { 1, 1, 1 }, { 0, 0, 0 }

-- Lighten or darken `c` step by step until it stands out from `against`.
function Palette.EnsureContrast(c, against, minimum)
  if Palette.Contrast(c, against) >= minimum then return c end
  local target = Palette.Luminance(against) < 0.4 and WHITE or BLACK
  for step = 1, 20 do
    local tried = Palette.Mix(c, target, step * 0.05)
    if Palette.Contrast(tried, against) >= minimum then return tried end
  end
  return target
end

-- Text that can always be read on `bg`.
function Palette.TextOn(bg)
  if Palette.Contrast(WHITE, bg) >= Palette.Contrast(BLACK, bg) then return { 1, 1, 1 } end
  return { 0.08, 0.06, 0.04 }
end

-- The neutral Hearthsquare look: Blizzard gold on dark panels.
Palette.NEUTRAL = {
  name = "neutral",
  panel = { 0.07, 0.06, 0.05 },   -- dark panel background
  primary = { 0.55, 0.42, 0.18 }, -- bronze
  trim = { 1.0, 0.82, 0.0 },      -- Blizzard gold
  accent = { 0.82, 0.62, 0.30 },  -- warm parchment gold
  heading = { 1.0, 0.82, 0.0 },
  text = { 0.95, 0.93, 0.88 },
  muted = { 0.62, 0.60, 0.56 },
  gold = { 1.0, 0.82, 0.0 },      -- gold text on dark panels (the trim)
}

-- Turn tabard colors into a full, readable theme.
--   background -> primary, border -> trim, emblem -> accent
-- base: the dark-surface colors of the current look (Theme:Base()), Palette.NEUTRAL when not given.
function Palette.FromTabard(bg, border, emblem, base)
  base = base or Palette.NEUTRAL
  local panel = base.panel
  local p = {
    name = "guild",
    panel = panel,
    primary = Palette.EnsureContrast(bg, panel, 2.0),
    trim = Palette.EnsureContrast(border, panel, 3.0),
    accent = Palette.EnsureContrast(emblem, panel, 3.0),
    text = base.text,
    muted = base.muted,
  }
  p.heading = Palette.EnsureContrast(p.trim, panel, 4.5)
  p.gold = p.heading -- gold text on the dark surface follows the tabard's trim
  return p
end
