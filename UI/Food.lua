-- Module: UI.Food
-- Purpose: Which Mages can be ordered from and what each offers, for the Provisions tab. No frames.
-- From: UI/Eats/Shop.lua of Wuber and Wyft
--
local _, W = ...
local Mod = W.Module("UI.Food", { "Eats.Core", "Eats.Items", "Eats.Net", "Eats.Order" })
local Eats = W.Eats
if not Eats.ENABLED then return end
local WORDS = W.LWords(function() return { combat = W.L["After combat"] } end)

local function has(c, kind)
	local v = c and c[kind]
	return v == "r" or (tonumber(v) or 0) >= (Eats.TUNE.stackSize or 20)
end

local function canMake(c, kind)
	if not (Eats.RANKS and c) then return false end
	local m = kind == "water" and c.maxWater or c.maxFood
	return type(m) == "number" and m > 0
end

local function offers(c, kind)
	return has(c, kind) or canMake(c, kind)
end

local function listed()
	local out = {}
	for _, c in ipairs(Eats.Couriers()) do
		if offers(c, "water") or offers(c, "food") then out[#out + 1] = c end
	end
	if Eats.RANKS and #out > 1 then
		local lv = Eats.MyLevel()
		local bestW = lv and Eats.BestRank("water", lv) or nil
		local bestF = lv and Eats.BestRank("food", lv) or nil
		local function bestScore(c)
			if not lv then return 0 end
			local s = 0
			if bestW and type(c.maxWater) == "number" and c.maxWater >= bestW.rank then s = s + 1 end
			if bestF and type(c.maxFood) == "number" and c.maxFood >= bestF.rank then s = s + 1 end
			return s
		end
		table.sort(out, function(a, b)
			local sa, sb = bestScore(a), bestScore(b)
			if sa ~= sb then return sa > sb end
			local za, zb = a.sameZone == true, b.sameZone == true
			if za ~= zb then return za end
			local fa, fb = a.fee or 0, b.fee or 0
			if fa ~= fb then return fa < fb end
			if a.age ~= b.age then return a.age < b.age end
			return a.key < b.key
		end)
	end
	return out
end

local function kindChoices(kind, c)
	if not Eats.RANKS then return nil end
	local lv = Eats.MyLevel()
	if not lv then return nil end
	local list = Eats.RankChoices(kind, lv, c)
	if #list == 0 then return nil end
	return list, lv
end

local function note(why, secs)
	if why == "combat" then return WORDS.combat end
	if why == "live" then return W.L["You already have an order"] end -- drawn by a T.Para line (wraps; the card grows)
	if why == "wait" then return W.Lf("Wait %d s before ordering again", tonumber(secs) or 30) end -- drawn by a T.Para line (wraps)
	if why == "limit" then return W.L["Too many orders. Try again in a few minutes."] end -- drawn by a T.Para line (wraps)
	if why == "zone" then return W.L["The game didn't say which zone you're in"] end -- drawn by a T.Para line (wraps)
	if why == "mage" then return W.L["That Mage isn't delivering any more"] end -- drawn by a T.Para line (wraps)
	if why == "send" then return W.L["Orders aren't getting through on this client"] end -- drawn by a T.Para line (wraps)
	if why == "fee" then return W.L["Their price has just changed."] end -- drawn by a T.Para line (wraps)
	return nil
end

Mod.has, Mod.canMake, Mod.offers, Mod.listed, Mod.kindChoices, Mod.note = has, canMake, offers, listed, kindChoices, note
