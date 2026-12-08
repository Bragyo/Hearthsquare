-- Where each section's building sits on a town's painted plate (0-1 across the
-- plate, top-left is 0,0). Read off the plates in art/raw/plates by eye: first
-- estimates, checked in testing (TEST-PLAN A4). Sections a town has no building
-- for are listed on the town's signpost instead.
local _, HSQ = ...
local Towns = HSQ.Towns

Towns.PLATES = {
  stormwind = { square = { 0.66, 0.60 }, tavern = { 0.59, 0.67 }, treasury = { 0.73, 0.67 }, heroes = { 0.23, 0.45 },
    townhall = { 0.65, 0.18 }, officers = { 0.74, 0.12 }, barracks = { 0.85, 0.50 }, artisans = { 0.76, 0.36 },
    gate = { 0.79, 0.76 }, records = { 0.57, 0.42 }, watchtower = { 0.14, 0.28 }, loot = { 0.49, 0.67 } },
  ironforge = { square = { 0.50, 0.42 }, tavern = { 0.20, 0.40 }, treasury = { 0.30, 0.62 }, townhall = { 0.36, 0.48 },
    records = { 0.76, 0.18 }, barracks = { 0.78, 0.62 }, artisans = { 0.60, 0.34 }, gate = { 0.50, 0.82 },
    heroes = { 0.28, 0.16 }, loot = { 0.22, 0.73 } },
  darnassus = { square = { 0.50, 0.30 }, tavern = { 0.63, 0.21 }, treasury = { 0.45, 0.46 }, heroes = { 0.38, 0.63 },
    barracks = { 0.73, 0.48 }, townhall = { 0.20, 0.15 }, artisans = { 0.58, 0.33 } },
  orgrimmar = { square = { 0.47, 0.42 }, tavern = { 0.39, 0.52 }, treasury = { 0.56, 0.44 }, townhall = { 0.48, 0.15 },
    officers = { 0.57, 0.09 }, barracks = { 0.85, 0.13 }, artisans = { 0.63, 0.56 }, gate = { 0.12, 0.46 },
    heroes = { 0.27, 0.63 }, records = { 0.80, 0.40 } },
  thunderbluff = { square = { 0.40, 0.40 }, tavern = { 0.33, 0.30 }, treasury = { 0.49, 0.30 }, gate = { 0.20, 0.62 },
    heroes = { 0.62, 0.62 }, barracks = { 0.17, 0.20 }, townhall = { 0.80, 0.20 }, artisans = { 0.45, 0.49 } },
  undercity = { square = { 0.50, 0.66 }, tavern = { 0.62, 0.58 }, treasury = { 0.40, 0.56 }, gate = { 0.75, 0.71 },
    townhall = { 0.50, 0.36 }, barracks = { 0.25, 0.42 }, artisans = { 0.78, 0.35 }, records = { 0.32, 0.20 } },
  darkshire = { square = { 0.46, 0.56 }, tavern = { 0.79, 0.47 }, townhall = { 0.565, 0.21 }, artisans = { 0.33, 0.38 },
    loot = { 0.18, 0.49 }, barracks = { 0.33, 0.72 }, gate = { 0.78, 0.17 }, heroes = { 0.87, 0.66 } },
  goldshire = { square = { 0.48, 0.45 }, tavern = { 0.27, 0.25 }, artisans = { 0.70, 0.50 } },
  lakeshire = { square = { 0.78, 0.72 }, tavern = { 0.40, 0.32 }, townhall = { 0.60, 0.24 }, gate = { 0.22, 0.18 } },
  sentinelhill = { square = { 0.52, 0.50 }, watchtower = { 0.66, 0.18 }, tavern = { 0.24, 0.36 }, gate = { 0.82, 0.52 } },
  southshore = { square = { 0.45, 0.45 }, tavern = { 0.20, 0.42 }, townhall = { 0.35, 0.12 }, gate = { 0.85, 0.30 } },
  menethil = { square = { 0.45, 0.35 }, tavern = { 0.40, 0.26 }, townhall = { 0.70, 0.16 }, gate = { 0.85, 0.56 },
    watchtower = { 0.20, 0.55 } },
  theramore = { square = { 0.45, 0.45 }, tavern = { 0.30, 0.35 }, townhall = { 0.50, 0.26 }, gate = { 0.62, 0.40 },
    watchtower = { 0.20, 0.66 } },
  crossroads = { square = { 0.50, 0.49 }, tavern = { 0.65, 0.23 }, gate = { 0.80, 0.38 }, watchtower = { 0.24, 0.17 } },
  razorhill = { square = { 0.50, 0.45 }, tavern = { 0.22, 0.22 }, barracks = { 0.62, 0.16 }, watchtower = { 0.12, 0.50 } },
  brill = { square = { 0.45, 0.45 }, tavern = { 0.25, 0.60 }, townhall = { 0.48, 0.16 }, heroes = { 0.78, 0.22 } },
  tarrenmill = { square = { 0.45, 0.45 }, tavern = { 0.25, 0.36 }, gate = { 0.70, 0.80 } },
  bloodhoof = { square = { 0.48, 0.45 }, tavern = { 0.70, 0.50 }, gate = { 0.35, 0.14 } },
  sepulcher = { square = { 0.47, 0.55 }, tavern = { 0.75, 0.40 }, gate = { 0.85, 0.65 }, heroes = { 0.30, 0.15 } },
  gromgol = { square = { 0.50, 0.45 }, tavern = { 0.72, 0.25 }, gate = { 0.18, 0.22 } },
  -- plates painted 2026-12-02 (art batch S1); first estimates by eye
  bootybay = { square = { 0.45, 0.48 }, tavern = { 0.42, 0.20 }, treasury = { 0.30, 0.35 }, gate = { 0.23, 0.17 },
    watchtower = { 0.66, 0.13 }, artisans = { 0.56, 0.64 }, loot = { 0.72, 0.66 } },
  gadgetzan = { square = { 0.51, 0.42 }, tavern = { 0.30, 0.25 }, treasury = { 0.71, 0.25 }, gate = { 0.49, 0.72 },
    artisans = { 0.72, 0.52 }, watchtower = { 0.145, 0.42 } },
  everlook = { square = { 0.50, 0.48 }, tavern = { 0.57, 0.29 }, treasury = { 0.785, 0.36 }, gate = { 0.47, 0.79 },
    artisans = { 0.75, 0.625 } },
}

-- The painted plate's texture for a town (nil if none or the look is off).
function Towns.PlateTexture(key)
  local media = HSQ.MediaData
  local file = media and media.towns and media.towns[key]
  if not file or not (HSQ.Skin and HSQ.Skin:Enabled()) then return nil end
  return media.root .. file, media.townPlateBottom or 1
end
