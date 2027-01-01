-- Hearthsquare is installed, but from before the two could share one engine: this addon
-- stays asleep, and says so once when it is asked for. Nothing here loads otherwise.
local _, HSQ = ...
if not rawget(HSQ, "off") then return end

local TEXT = {
  enUS = "Hearthsquare runs your loot. Update Hearthsquare to version 2.0.4 or later and Hearthsquare Loot takes over its loot pages.",
  deDE = "Hearthsquare verwaltet Eure Beute. Aktualisiert Hearthsquare auf Version 2.0.4 oder neuer, dann übernimmt Hearthsquare Loot die Beuteseiten.",
  esES = "Hearthsquare lleva tu botín. Actualiza Hearthsquare a la versión 2.0.4 o posterior y Hearthsquare Loot se encargará de sus páginas de botín.",
  frFR = "Hearthsquare gère votre butin. Mettez Hearthsquare à jour vers la version 2.0.4 ou plus récente et Hearthsquare Loot reprendra ses pages de butin.",
  ptBR = "O Hearthsquare cuida do seu saque. Atualize o Hearthsquare para a versão 2.0.4 ou mais recente e o Hearthsquare Loot assume as páginas de saque dele.",
  ruRU = "Добычей занимается Hearthsquare. Обновите Hearthsquare до версии 2.0.4 или новее, и Hearthsquare Loot возьмёт на себя его страницы добычи.",
}
TEXT.esMX = TEXT.esES
local function say()
  local text = TEXT[_G.GetLocale and _G.GetLocale() or "enUS"] or TEXT.enUS
  if _G.DEFAULT_CHAT_FRAME then _G.DEFAULT_CHAT_FRAME:AddMessage("|cffd4af37Hearthsquare Loot|r: " .. text) end
end
SLASH_HEARTHSQUARELOOT1, SLASH_HEARTHSQUARELOOT2 = "/hsl", "/hsloot"
SlashCmdList.HEARTHSQUARELOOT = say
function HearthsquareLoot_OnAddonCompartmentClick() say() end
function HearthsquareLoot_Toggle() say() end
