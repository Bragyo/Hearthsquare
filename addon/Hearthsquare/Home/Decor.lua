-- Decorations for the Base Builder and holidays: all in-game art, referenced by
-- path or atlas name (atlases confirmed on WoW: Forever by the probe).
local _, HSQ = ...
local Decor = {}
HSQ.Decor = Decor

local I = "Interface\\Icons\\"
Decor.LIST = {
  { key = "banner", label = "Guild banner", atlas = "communities-guildbanner-background", size = 40, tint = "primary" },
  { key = "alliance", label = "Alliance standard", atlas = "AllianceEmblem", size = 30 },
  { key = "horde", label = "Horde standard", atlas = "HordeEmblem", size = 30 },
  { key = "lantern", label = "Lantern", texture = I .. "INV_Misc_Lantern_01", size = 22 },
  { key = "torch", label = "Torch", texture = I .. "INV_Torch_Lit", size = 22 },
  { key = "crate", label = "Supply crate", texture = I .. "INV_Crate_01", size = 22 },
  { key = "flowers", label = "Flowers", texture = I .. "INV_Misc_Flower_01", size = 20 },
  { key = "shield", label = "Shield display", texture = I .. "INV_Shield_06", size = 24 },
  { key = "sword", label = "Weapon rack", texture = I .. "INV_Sword_04", size = 24 },
  { key = "books", label = "Book stack", texture = I .. "INV_Misc_Book_09", size = 20 },
  { key = "mug", label = "Tavern table", texture = I .. "INV_Drink_05", size = 20 },
  { key = "coins", label = "Treasure", texture = I .. "INV_Misc_Coin_02", size = 20 },
  { key = "anvil", label = "Anvil", texture = I .. "Trade_BlackSmithing", size = 22 },
  { key = "trophy", label = "Dragon head", texture = I .. "INV_Misc_Head_Dragon_01", size = 26 },
  { key = "mail", label = "Mailbox", atlas = "Mailbox", size = 22 },
  { key = "food", label = "Food stall", atlas = "Food", size = 22 },
  { key = "rune", label = "Hearthstone", texture = I .. "INV_Misc_Rune_01", size = 22 },
}
Decor.BY_KEY = {}
for _, d in ipairs(Decor.LIST) do Decor.BY_KEY[d.key] = d end

-- Holiday decorations scattered around the square.
Decor.SEASONAL = {
  hallowsend = { I .. "INV_Misc_Bone_HumanSkull_01", I .. "INV_Misc_Lantern_01" },
  winterveil = { I .. "INV_Holiday_Christmas_Present_01", I .. "INV_Misc_Gift_01" },
  darkmoon = { I .. "INV_Misc_Ticket_Darkmoon_01", I .. "INV_Misc_Ticket_Tarot_Portal_01" },
  love = { I .. "INV_ValentinesCandy" },
  lunar = { I .. "INV_Misc_ElvenCoins" },
  midsummer = { I .. "INV_SummerFest_Symbol_High" },
  harvest = { I .. "INV_Misc_Food_33" },
}

-- Put decoration art on a texture.
function Decor.Apply(texture, d)
  if d.atlas and texture.SetAtlas then
    local ok = pcall(texture.SetAtlas, texture, d.atlas)
    if ok then return end
  end
  texture:SetTexture(d.texture or (I .. "INV_Misc_QuestionMark"))
  texture:SetTexCoord(0.07, 0.93, 0.07, 0.93)
end
