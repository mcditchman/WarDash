-- Module: Eats.Advert
-- Purpose: The Mage's advert for food and water: its words, and what a click on Advertise posts now (W.Adverts says where). Only the Mage's
--   own click on the secure button posts it. English: it goes to other players' chat.
-- API: Eats.ADVERT_LINE, Eats.AdvertText, Eats.AdvertPlan
-- From: Eats/Advert.lua of Wuber 2.6.0
--
local _, W = ...
local Eats = W.Mod("Eats.Core")
W.Module("Eats.Advert", { "Eats.Core", "Eats.Switch", "Eats.Mage" })
if not Eats.ENABLED then return end

Eats.ADVERT_LINE = "Conjured food & water, up to 6 stacks for %s. I come to you. Whisper me."

function Eats.AdvertText()
	local price = W.Money(Eats.Fee())
	return W.Messages.Own("foodad", { price = price }) or Eats.ADVERT_LINE:format(price)
end

-- W.Adverts.Plan's plan, or nil and why: also "off" (Eats is not on), "signup", "test" (the test addon's test mode)
function Eats.AdvertPlan()
	if not Eats.IsOn() then return nil, "off" end
	if not Eats.SignedUp() then return nil, "signup" end
	local ok, own = pcall(W.DriverBeacon)
	if ok and type(own) == "table" and own.only then return nil, "test" end
	return W.Adverts.Plan(Eats.AdvertText())
end
