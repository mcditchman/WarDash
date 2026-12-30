-- Module: UI.Provisions
-- Purpose: The Provisions tab: Mages who deliver water and food, and the player's own order. Listing yourself as
--   such a Mage is on UI.Services.
-- API: Mod.Rows, Mod.SelectMage, Mod.OrderClick, Mod.Step, Mod.state
-- From: UI/Classic.lua, written for Wyft's classic view
--
local _, W = ...
local Mod = W.Module("UI.Provisions", { "UI.Kit", "UI.Food", "UI.List", "UI.Window" })
local KitMod, Food, List, Win = W.Mod("UI.Kit"), W.Mod("UI.Food"), W.Mod("UI.List"), W.Mod("UI.Window")
local now, money, note, text = KitMod.now, KitMod.money, Win.note, KitMod.text
local Eats, H = W.Eats, W.Hitch
local ACTION_HOLD = 1
local KINDS = { "water", "food" }
local BASKET_H = 66

local st = { sort = { key = "fee", desc = false }, mage = nil, water = 0, food = 0, waterId = nil, foodId = nil }
Mod.state = st

local function stockText(c, kind)
	if Food.has(c, kind) then return c[kind] == "r" and W.L["Ready now"] or W.Lf("%d ready", tonumber(c[kind]) or 0) end
	return Food.canMake(c, kind) and W.L["Made to order"] or "-"
end

function Mod.Rows(sort)
	if not Eats.IsOn() then return {} end
	local out = {}
	for _, c in ipairs(Food.listed()) do
		local fee = tonumber(c.fee) or 0
		out[#out + 1] = {
			key = c.key, who = W.ShowName(tostring(c.name), "mage", "as"),
			zone = c.sameZone and W.L["In your zone"] or W.Mod("Eats.Order").zoneName(c.map) or "?",
			water = stockText(c, "water"), food = stockText(c, "food"), fee = fee, price = fee,
			order = c.sameZone and 0 or 1, fav = KitMod.favMage(c.key), tie = W.TieRank(c.key),
		}
	end
	for _, c in ipairs(H.Cooks()) do
		out[#out + 1] = {
			key = c.key, who = W.ShowName(c.name, "mage", "as"), zone = c.sameZone and W.L["In your zone"] or c.place and W.PlaceLabel(c.place) or "?",
			water = stockText(c, "water"), food = stockText(c, "food"), fee = c.fee, price = c.fee, each = true,
			order = c.sameZone and 0 or 1, fav = KitMod.favMage(c.key), tie = W.TieRank(c.key),
		}
	end
	return List.Sort(out, sort or st.sort)
end

local function courierNow()
	if not (st.mage and Eats.IsOn()) then return nil end
	for _, c in ipairs(Eats.Couriers()) do if c.key == st.mage.key then return c end end
	for _, c in ipairs(H.Cooks()) do if c.key == st.mage.key then return c end end
end

function Mod.SelectMage(key)
	st.mage = { key = key }
	st.waterId, st.foodId = nil, nil
	local c = courierNow()
	if not c then st.mage = nil return end
	st.mage.fee = tonumber(c.fee) or 0 -- (the fee the player agrees to)
	for _, kind in ipairs(KINDS) do if not Food.offers(c, kind) then st[kind] = 0 end end
	Win.Dirty()
end

local function liveOrder()
	local o = Eats.IsOn() and Eats.MyOrder() or nil
	return o, o ~= nil and (o.state == "waiting" or o.state == "accepted")
end

-- The rank picked for a kind, or the best this Mage makes for the player's level: its choice, all choices.
local function pickedRank(c, kind)
	local list = Food.kindChoices(kind, c)
	if not list then return nil end
	if c.hitch then return list[1], { list[1] } end -- (they bring the best they can; the order doesn't say which)
	for _, ch in ipairs(list) do if ch.id == st[kind .. "Id"] then return ch, list end end
	return list[1], list
end

function Mod.OrderClick()
	if now() < (st.holdTill or 0) then return end
	st.holdTill = now() + ACTION_HOLD
	if W.InCombat() then note(W.L["After combat"]) return Win.Refresh() end
	if H.Live() then return W.Mod("UI.Ride").Open() end
	local o, live = liveOrder()
	if live then
		Eats.CancelOrder(o.id)
		return Win.Refresh()
	end
	local c = courierNow()
	if not c then note(W.L["That Mage isn't delivering any more"]) return Win.Refresh() end
	if c.hitch then
		if st.water + st.food == 0 then note(W.L["Add water or food first."]) return Win.Refresh() end
		if c.fee > st.mage.fee then
			st.mage.fee = c.fee
			note(W.Lf("The price is now %s a stack. Click again to order.", money(c.fee)))
			return Win.Refresh()
		end
		local m, no = H.Request(c.key, "food", nil, { water = st.water, food = st.food })
		if m then
			st.water, st.food = 0, 0
			W.Mod("UI.Ride").Follow()
		else note(no == "active" and W.L["You already have a trip under way"] or no == "where" and Food.note("zone") or W.L["Couldn't send the order"]) end
		return Win.Refresh()
	end
	local rows = {}
	for _, kind in ipairs(KINDS) do
		if st[kind] > 0 and Food.offers(c, kind) then
			local ch = pickedRank(c, kind)
			rows[#rows + 1] = { item = ch and ch.id or (kind == "water" and "w" or "f"), stacks = st[kind] }
		end
	end
	if #rows == 0 then note(W.L["Add water or food first."]) return Win.Refresh() end
	local id, why, secs = Eats.PlaceOrder(c.key, rows, st.mage.fee)
	if id then
		st.water, st.food = 0, 0
	else
		note(Food.note(why, secs) or W.L["Couldn't send the order"])
		if why == "fee" then st.mage.fee = tonumber(c.fee) or 0 end
	end
	Win.Refresh()
end

function Mod.Step(kind, by)
	local c = courierNow()
	if not c or not Food.offers(c, kind) then return end
	local n = st[kind] + by
	if n < 0 or st.water + st.food + by > Eats.EATS.MAX_STACKS then return end
	st[kind] = n
	Win.Refresh()
end

local function build(page, f)
	local head = text(page, "GameFontNormalSmall")
	head:SetPoint("TOPLEFT", f, "TOPLEFT", 68, -36)
	head:SetWidth(610)
	head:SetText(W.L["Your Mage comes to you. Your spot is shared with them until the order ends."])

	local top = CreateFrame("Frame", nil, page)
	top:SetPoint("TOPLEFT")
	top:SetPoint("BOTTOMRIGHT")
	page.top = top
	-- what to order: there once a Mage is picked
	local basket = CreateFrame("Frame", nil, page)
	basket:SetPoint("BOTTOMLEFT")
	basket:SetPoint("BOTTOMRIGHT")
	basket:SetHeight(BASKET_H)
	page.basket = basket
	local rule = basket:CreateTexture(nil, "ARTWORK")
	rule:SetColorTexture(1, 0.82, 0, 0.35)
	rule:SetHeight(1)
	rule:SetPoint("TOPLEFT", 4, 0)
	rule:SetPoint("TOPRIGHT", -4, 0)
	page.total = text(basket, "GameFontNormalSmall", "RIGHT")
	page.total:SetPoint("BOTTOMRIGHT", -10, 26)
	page.list = List.Make(top, {
		{ star = function(r) KitMod.toggleMage(r.key) end, w = 24 },
		{ label = W.L["Mage"], w = 160, sort = "who", text = function(r) return r.fav and "|cffffd100" .. r.who .. "|r" or r.who end },
		{ label = W.L["Location"], w = 130, sort = "zone", text = function(r) return r.zone end },
		{ label = W.L["Fee"], w = 100, sort = "fee", right = true, text = function(r) return r.each and W.Lf("%s each", money(r.fee)) or money(r.fee) end,
			tip = W.L["For the whole order, or for each stack where it says so."] },
		{ label = W.L["Water"], w = 121, sort = "water", text = function(r) return r.water end },
		{ label = W.L["Food"], w = 121, sort = "food", text = function(r) return r.food end },
	}, st.sort, { pick = function(r, mouse) if mouse == "RightButton" then KitMod.toggleMage(r.key) else Mod.SelectMage(r.key) end end, changed = Win.Refresh })

	page.kinds = {}
	for i, kind in ipairs(KINDS) do
		local k = CreateFrame("Frame", nil, basket)
		k:SetSize(500, 28)
		k:SetPoint("BOTTOMLEFT", 6, (2 - i) * 30 + 2)
		local label = text(k, "GameFontNormal")
		label:SetPoint("LEFT", 0, 0)
		label:SetWidth(50)
		label:SetText(kind == "water" and W.L["Water"] or W.L["Food"])
		k.rank = KitMod.dropdown(k, 260, function(root)
			local c = courierNow()
			if not c then return end
			local _, list = pickedRank(c, kind)
			for _, ch in ipairs(list or {}) do
				local name = Eats.ItemName(ch.id)
				root:CreateRadio(ch.ready and W.Lf("%s (ready)", name) or name,
					function(id) local cur = pickedRank(c, kind) return cur ~= nil and cur.id == id end,
					function(id) st[kind .. "Id"] = id Win.Refresh() end, ch.id)
			end
		end)
		k.rank:SetPoint("LEFT", label, "RIGHT", 4, 0)
		k.less = KitMod.button(k, "-", 26, function() Mod.Step(kind, -1) end)
		k.less:SetPoint("LEFT", k.rank, "RIGHT", 14, 0)
		k.count = text(k, "GameFontHighlight", "CENTER")
		k.count:SetPoint("LEFT", k.less, "RIGHT", 0, 0)
		k.count:SetWidth(80)
		k.more = KitMod.button(k, "+", 26, function() Mod.Step(kind, 1) end)
		k.more:SetPoint("LEFT", k.count, "RIGHT", 0, 0)
		page.kinds[kind] = k
	end

	page.order = KitMod.button(page, "", 140, Mod.OrderClick)
	page.got = KitMod.button(page, W.L["I Got It"], 110, function()
		local o = liveOrder()
		if W.InCombat() then note(W.L["After combat"]) elseif o then Eats.GotIt(o.id) end
		Win.Refresh()
	end)
	Win.Bar({ page.order, page.got })
	KitMod.tip(page.got, W.L["I Got It"], W.L["Only needed when the trade went through but the order is still open here."])
end

local function draw(page)
	local on = Eats.IsOn()
	local rows = Mod.Rows()
	local c = courierNow()
	if st.mage and not c then st.mage = nil end
	if c then st.mage.fee = math.min(st.mage.fee, tonumber(c.fee) or 0) end
	local o, live = liveOrder()
	local trip = not live and H.Live()
	page.basket:SetShown(c ~= nil and not live and not trip)
	page.top:SetPoint("BOTTOMRIGHT", 0, c and not live and not trip and BASKET_H or 0)
	page.list.Set(rows, st.mage and st.mage.key, on and W.L["No Mages are delivering right now. New ones appear here by themselves."] or W.L["Food and water deliveries are turned off."],
		not on and { W.L["Turn On Deliveries"], function() Eats.SetOn(true) if Eats.IsOn() then Eats.AskMages() end Win.Refresh() end } or nil)
	local total = st.water + st.food
	for kind, k in pairs(page.kinds) do
		local can = c ~= nil and not live and Food.offers(c, kind)
		local ch = can and pickedRank(c, kind) or nil
		k.rank:SetEnabled(ch ~= nil)
		k.rank.Sync(tostring(st.mage and st.mage.key) .. "|" .. tostring(ch and ch.id))
		k.count:SetText(W.Plural(st[kind], "%d stack", "%d stacks"))
		k.less:SetEnabled(can and st[kind] > 0)
		k.more:SetEnabled(can and total < Eats.EATS.MAX_STACKS)
	end
	page.total:SetText(W.Lf("%d of %d stacks", total, Eats.EATS.MAX_STACKS))
	-- (a trip with a seller from Hitchhiker is followed in the small window)
	page.order:SetText(live and W.L["Cancel Order"] or trip and (H.Mine().service == "food" and W.L["Show Order"] or W.L["Show Trip"]) or W.L["Place Order"])
	page.order:SetShown(live or trip or c ~= nil)
	page.order:SetEnabled(live or trip or c ~= nil and total > 0)
	page.got:SetShown(live and o.state == "accepted")
	if live then
		if o.state ~= "accepted" then return Eats.StatusText(o) end
		return Eats.TradeWarning(o.id) or Eats.StatusText(o) .. "  " .. W.Lf("Fee: %s", W.Money(o.fee or 0))
	end
	if trip then return W.Mod("UI.Travel").HitchText() end
	if c and c.hitch then
		return W.Lf("%s: %s for each stack.", W.ShowName(c.name, "mage", "as"), money(c.fee)) .. (total > 0 and " " .. W.Lf("Together: %s", money(c.fee * total)) or "")
	end
	if c then return W.Lf("%s: delivery fee %s", W.ShowName(tostring(c.name), "mage", "as"), money(tonumber(c.fee) or 0)) end
	return o and Eats.StatusText(o) or #rows > 0 and W.L["Pick a Mage to order from."] or ""
end

Win.Page({ id = "provisions", label = W.L["Provisions"], icon = "INV_Drink_18", build = build, draw = draw, open = function() if Eats.IsOn() then Eats.AskMages() H.Ask() end end })
