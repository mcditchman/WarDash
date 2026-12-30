-- Module: UI.Services
-- Purpose: The My Services tab: listing yourself. A Warlock: open and close, price, place, the clickers, the riders. A Mage: deliver
--   water and food, or open portals: the price, the orders. Anybody else: the crew they click portals for. The engine (W.Drive, W.Eats) does the work.
-- API: Mod.RiderRows, Mod.StateText, Mod.SetOpen, Mod.AdvertPlan, Mod.OrderRows
--
local _, W = ...
local Mod = W.Module("UI.Services", { "UI.Kit", "UI.Secure", "UI.List", "UI.Window" })
local KitMod, SecureMod, List, Win = W.Mod("UI.Kit"), W.Mod("UI.Secure"), W.Mod("UI.List"), W.Mod("UI.Window")
local money, note, text, now = KitMod.money, Win.note, KitMod.text, KitMod.now
local DR, Eats, P, Own = W.Drive, W.Eats, W.Portals, W.Mod("Net.Own")

local st = { riders = { key = "n", desc = false }, orders = { key = "n", desc = false }, portals = { key = "n", desc = false }, rider = nil, orderId = nil }
Mod.state = st

local OPEN_WHY = W.LWords(function() return {
	crew = W.L["A summon needs 2 others in your group to click the portal. Add them under Clickers."],
	summoner = W.L["Choose who summons first: a Warlock has to cast"],
	class = W.L["Only Warlocks can sell summons."],
	rr = W.L["Your old summoning addon is still on"],
	provider = W.L["Another addon drives for you right now"],
} end)
local ADVERT_WHY = W.LWords(function() return {
	combat = W.L["Not in combat"], channel = W.L["You're in none of your ticked channels here."], crew = W.L["No adverts while your crew is not complete."],
	none = W.L["Tick a channel first, in the menu beside Advertise."], spam = W.L["The spam filter refused your advert. Change it in Settings, Messages."],
	paused = W.L["No adverts while your portals are paused."],
} end)

-- Advertise and the menu of the channels it posts to: one line for each click, in one ticked channel after the other.
local function adverts(p, f, name, plan)
	p.advert = KitMod.button(p, W.L["Advertise"], 90, function()
		local _, why = plan()
		note(ADVERT_WHY[why or ""] or W.L["Couldn't post the advert"])
		Win.Refresh()
	end)
	p.advert:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -31)
	KitMod.tip(p.advert, W.L["Advertise"], W.L["Each click posts one line, in the next channel you ticked."])
	SecureMod.Cover(name, p.advert, plan, function(done)
		W.Adverts.Posted(done)
		local after = W.Adverts.Next()
		note(after and after.id ~= done.id and W.Lf("Posted in %s. Next: %s.", done.label, after.label) or W.Lf("Posted in %s.", done.label))
		Win.Refresh()
	end, function() return plan() ~= nil end)
	p.where = KitMod.dropdown(p, 122, function(root)
		if root.CreateTitle then root:CreateTitle(W.L["Advertise in"]) end
		for _, a in ipairs(W.Adverts.List()) do
			root:CreateCheckbox(a.here and a.label or "|cff808080" .. W.Lf("%s (not here)", a.label) .. "|r", function(id)
				for _, x in ipairs(W.Adverts.List()) do if x.id == id then return x.on end end
				return false
			end, function(id)
				for _, x in ipairs(W.Adverts.List()) do if x.id == id then W.Adverts.Set(id, not x.on) break end end
				Win.Refresh()
			end, a.id)
		end
	end)
	p.where:SetPoint("RIGHT", p.advert, "LEFT", -4, 0)
	function p.where.Draw()
		local a = W.Adverts.Next()
		p.where:OverrideText(a and W.Lf("Next: %s", a.label) or W.L["Pick channels"])
	end
end

-- Listed or not, as the status menu of the friends list looks: a dot and a word. pick(id) changes it; Draw(id, shown, pause): the choice,
-- what the closed menu shows when that differs ("paused": by itself), and whether Paused can be chosen.
local STATUS = W.LWords(function() return {
	open = "|TInterface\\FriendsFrame\\StatusIcon-Online:14:14:0:0|t |cff40ff40" .. W.L["Open"] .. "|r",
	paused = "|TInterface\\FriendsFrame\\StatusIcon-Away:14:14:0:0|t |cffffd100" .. W.L["Paused"] .. "|r",
	closed = "|TInterface\\FriendsFrame\\StatusIcon-Offline:14:14:0:0|t |cffa0a0a0" .. W.L["Closed"] .. "|r",
} end)
local function status(p, f, tipText, pick)
	local id, canPause = "closed", false
	p.open = KitMod.dropdown(p, 110, function(root)
		for _, c in ipairs({ "open", "paused", "closed" }) do
			if c ~= "paused" or canPause then
				root:CreateRadio(STATUS[c], function(v) return v == id end, function(v)
					if v ~= id then pick(v) end
					Win.Refresh()
				end, c)
			end
		end
	end)
	p.open:SetPoint("LEFT", f, "TOPLEFT", 66, -42)
	if p.open.SetTooltip then p.open:SetTooltip(function(t) t:SetText(W.L["Your status"]) t:AddLine(tipText, 1, 1, 1, true) end) end
	function p.open.Draw(state, shown, pause)
		id, canPause = state, pause == true
		p.open:OverrideText(STATUS[shown or state])
	end
end

-- Why nobody hears what only WarDash's own network carries, or nil.
local function ownTrouble()
	if Own.Online() then return nil end
	local why = Own.Trouble()
	if why == "full" then return W.L["You're in too many chat channels: leave one so WarDash can join its own."] end
	if why == "refused" then return W.L["The game keeps WarDash out of its own channel. It tries again by itself."] end
	return W.L["Joining WarDash's own network..."]
end

---------------------------------------------------------------------------
-- A Warlock's side
---------------------------------------------------------------------------

function Mod.StateText(c)
	local s, due = c.state, DR.Due(c)
	if s == "lead" then return W.L["Asked in chat"] end
	if s == "queued" then return W.L["In line"] end
	if s == "invited" then return W.L["Invited"] end
	if s == "joined" then return W.L["In your group"] end
	if s == "summoning" then return W.L["Being summoned"] end
	if s == "waiting" then return W.L["Has the summon"] end
	if s == "arrived" then return due > 0 and W.L["Arrived, not paid"] or W.L["Arrived"] end
	if s == "paid" then return W.L["Paid"] end
	return W.L["Done"]
end

-- What a rider still owes: nothing once the ride is settled (one marked as paid by hand keeps the engine's own sum).
local function owes(c) return (c.state == "paid" or c.state == "done") and 0 or DR.Due(c) end

function Mod.RiderRows(sort)
	local out = {}
	for i, c in ipairs(DR.Sorted()) do
		out[#out + 1] = { key = c.key, n = i, who = W.ShowName(c.name, "rider", "as"), status = Mod.StateText(c), due = owes(c),
			since = c.at and math.max(0, now() - c.at) or nil, grey = c.state == "lead" or c.state == "done", c = c }
	end
	return List.Sort(out, sort or st.riders)
end

function Mod.SetOpen(on)
	local ok, why = DR.SetOpen(on)
	if on and not ok then
		note(OPEN_WHY[why or ""] or W.L["Couldn't open right now."])
	elseif on then
		DR.char().wizard = true -- (the engine's "set up your crew" question is answered)
		note(W.Lf("You're open: %s to %s.", W.Money(DR.char().price), W.PlaceLabel(DR.Dest())))
	else
		note(W.L["You're closed. Riders already with you stay listed."])
	end
	Win.Refresh()
	return ok
end

function Mod.AdvertPlan()
	if not DR.IsOpen() then return nil, "closed" end
	if DR.CrewStops() then return nil, "crew" end
	local own = DR.AdvertText()
	return W.AdvertPlan(DR.Dest(), DR.EffectivePrice(), { text = own ~= "" and own or nil })
end

local function savePrice(typed)
	local copper = W.ParseMoney(typed)
	if not copper then
		note(W.L["Type a price like 1g 50s."])
	else
		local set = DR.SetPrice(copper)
		note(set < W.MIN_PRICE and W.Lf("Your price is %s. Under %s only players with WarDash see you.", W.Money(set), W.Money(W.MIN_PRICE)) or W.Lf("Your price is %s.", W.Money(set)))
	end
	Win.Refresh()
end

-- The clickers: who is in the crew, who of the group could be, and taking them off again.
local function crewMenu(root)
	local crew, any = DR.Crew(), false
	local known = {}
	for _, m in ipairs(crew) do known[m.key] = true end
	for key, unit in pairs(DR.units) do
		if not known[key] and not DR.customers[key] then
			local name = W.UnitName(unit)
			if name then
				any = true
				local _, class = UnitClass(unit)
				root:CreateButton(W.Lf("Add %s", W.ShowName(name, "driver", "full")), function()
					W.Safe("crew", DR.AddPlainHelper, name, class == "WARLOCK" and "L" or nil)
					Win.Refresh()
				end)
			end
		end
	end
	for _, m in ipairs(crew) do
		if not m.me then
			any = true
			root:CreateButton(W.Lf("Remove %s", W.ShowName(m.name, "driver", "full")), function() W.Safe("crew", DR.RemoveCrew, m.name) Win.Refresh() end)
		end
	end
	if #crew > 1 then root:CreateButton(W.L["Invite Missing Clickers"], function() W.Safe("crew", DR.InviteMissingCrew) end) end
	if not any then root:CreateButton(W.L["Invite 2 players to your group first"], function() end) end
end

local function crewLine()
	local names = {}
	for _, m in ipairs(DR.Crew()) do
		if not m.me then
			local who = W.ShowName(m.name, "driver", "full")
			names[#names + 1] = m.here and who or "|cff999999" .. W.Lf("%s (not in your group)", who) .. "|r"
		end
	end
	return #names > 0 and table.concat(names, ", ") or W.L["Nobody yet. You need 2 others in your group."]
end

local function pickedRider() return st.rider and DR.customers[st.rider] or nil end

local function buildSell(page, f)
	local p = CreateFrame("Frame", nil, page)
	p:SetAllPoints()
	status(p, f, W.L["Open: riders see you. Paused: rides under way carry on and nobody new is invited. Closed: nobody sees you."], function(to)
		if to == "closed" then return Mod.SetOpen(false) end
		if not DR.IsOpen() then Mod.SetOpen(true) end
		if DR.IsOpen() then DR.SetPaused(to == "paused") end
	end)
	adverts(p, f, "WarDashAdvertButton", function() return Mod.AdvertPlan() end)

	KitMod.label(p, W.L["Price"], 8, -14)
	p.price = KitMod.edit(p, 80, savePrice)
	p.price:SetPoint("LEFT", p, "TOPLEFT", 74, -14)
	KitMod.tip(p.price, W.L["Price"], W.L["What each rider pays, like 1g 50s. Press Enter to save."])
	local to = KitMod.label(p, W.L["Summon to"], 180, -14)
	p.dest = KitMod.edit(p, 150, function(typed) DR.SetDest(typed) Win.Refresh() end)
	p.dest:SetPoint("LEFT", to, "RIGHT", 12, 0)
	KitMod.tip(p.dest, W.L["Summon to"], W.L["Where your riders land. Leave it empty to use the place you're standing in."])
	p.here = text(p, "GameFontDisableSmall")
	p.here:SetPoint("LEFT", p.dest, "RIGHT", 8, 0)
	p.here:SetWidth(230)

	KitMod.label(p, W.L["Clickers"], 8, -40)
	p.crewText = text(p)
	p.crewText:SetPoint("LEFT", p, "TOPLEFT", 70, -40)
	p.crewText:SetWidth(420)
	p.crew = KitMod.dropdown(p, 170, crewMenu)
	p.crew:SetPoint("RIGHT", p, "TOPRIGHT", -4, -40)
	if p.crew.SetDefaultText then p.crew:SetDefaultText(W.L["Add or Remove"]) end
	p.warn = text(p, "GameFontNormalSmall")
	p.warn:SetPoint("LEFT", p, "TOPLEFT", 8, -65)
	p.warn:SetWidth(660)

	local low = CreateFrame("Frame", nil, p)
	low:SetPoint("TOPLEFT", 0, -60)
	low:SetPoint("BOTTOMRIGHT")
	p.low = low
	p.list = List.Make(low, {
		{ label = W.L["Line"], w = 54, sort = "n", text = function(r) return tostring(r.n) end },
		{ label = W.L["Rider"], w = 200, sort = "who", text = function(r) return r.who end },
		{ label = W.L["Status"], w = 194, sort = "status", text = function(r) return r.status end },
		{ label = W.L["Owes"], w = 104, sort = "due", right = true, text = function(r) return r.due > 0 and W.MoneyIcons(r.due) or "-" end },
		{ label = W.L["Waiting"], w = 104, sort = "since", right = true, text = function(r) return r.since and ("%d:%02d"):format(math.floor(r.since / 60), r.since % 60) or "-" end },
	}, st.riders, { pick = function(r) st.rider = r.key end, changed = Win.Refresh })

	local function act(fn) return function()
		local c = pickedRider()
		if c then fn(c) DR.Changed() end
		Win.Refresh()
	end end
	p.drop = KitMod.button(p, W.L["Remove"], 90, act(function(c) DR.Do("DROP", c.name) end))
	p.paid = KitMod.button(p, W.L["Mark Paid"], 100, act(DR.MarkPaid))
	KitMod.tip(p.paid, W.L["Mark Paid"], W.L["For a rider who paid some other way than a trade. It ends their ride."])
	p.invite = KitMod.button(p, W.L["Invite"], 90, act(DR.Invite))
	Win.Bar({ p.drop, p.paid, p.invite })
	return p
end

-- What stops the sale now, the first of it (shards, the spell, the group's lead ...); the clickers have their own line.
local function warning()
	if DR.CrewShort() then return nil end
	for _, r in ipairs(DR.Readiness()) do
		if r.ok == false and not (r.fix and r.fix[1] == W.L["Set up my crew"]) then return r.text end
	end
	local why = DR.IsOpen() and DR.AutoPauseReason()
	if why == "away" then return W.L["Paused while you're away."] end
	if why == "instance" then return W.L["Paused while you're in an instance."] end
	if why == "flight" then return W.L["Paused while you're flying."] end
	return nil
end

local function drawSell(p)
	local ch, open = DR.char(), DR.IsOpen()
	p.open.Draw(not open and "closed" or DR.IsPaused() and "paused" or "open", open and DR.AutoPauseReason() ~= nil and "paused" or nil, open)
	p.advert:SetEnabled(open)
	p.where.Draw()
	p.price.Sync(W.Money(ch.price))
	p.dest.Sync(ch.dest)
	p.here:SetText(ch.dest == "" and W.Lf("Now: %s", W.PlaceLabel(DR.Dest())) or "")
	p.crewText:SetText(crewLine())
	local cheap = DR.EffectivePrice() < W.MIN_PRICE
	p.warn:SetText(warning() or cheap and open and ownTrouble() or cheap and W.Lf("Under %s only players with WarDash see you: Wuber and Wyft hide cheaper fares.", W.Money(W.MIN_PRICE)) or "")
	p.low:SetPoint("TOPLEFT", 0, (p.warn:GetText() or "") ~= "" and -78 or -60)
	local rows, c = Mod.RiderRows(), pickedRider()
	if not c then st.rider = nil end
	p.list.Set(rows, st.rider, open and W.L["No riders yet. Requests appear here, and the big button does the next step."]
		or W.L["Set your price, add 2 clickers from your group, then switch to Open."])
	for _, b in ipairs({ p.invite, p.paid, p.drop }) do b:SetShown(#rows > 0) end
	p.invite:SetEnabled(c ~= nil and (c.state == "lead" or DR.ClickInvites(c)))
	p.paid:SetEnabled(c ~= nil and owes(c) > 0 and (c.state == "waiting" or c.state == "arrived")) -- (before the summon it would end the ride)
	p.drop:SetEnabled(c ~= nil)
	if not open then return W.L["Riders can't see you until you switch to Open."] end
	return W.Lf("Listed: %s to %s.", W.Money(DR.EffectivePrice()), W.PlaceLabel(DR.Dest())) .. " " .. W.Lf("Today: %d rides, %s.", DR.session.rides, W.Money(DR.session.copper))
end

---------------------------------------------------------------------------
-- A Mage's side
---------------------------------------------------------------------------

function Mod.OrderRows(sort)
	local out = {}
	for i, o in ipairs(Eats.Offers()) do
		local _, what = Eats.OfferText(o)
		out[#out + 1] = { key = o.id, n = i, who = W.ShowName(tostring(o.buyerName or "?"), "rider", "as"), what = (what or ""):gsub("%s+$", ""):gsub("\n", ", "),
			zone = W.Mod("Eats.Order").zoneName(o.map) or "?", fee = o.fee or 0, status = o.state == "accepted" and W.L["Accepted"] or W.L["Waiting for you"], o = o }
	end
	return List.Sort(out, sort or st.orders)
end

local function pickedOrder()
	local first
	for _, o in ipairs(Eats.Offers()) do
		if o.id == st.orderId then return o end
		first = first or o
	end
	st.orderId = first and first.id or nil
	return first
end

local function targetMacro()
	local o = pickedOrder()
	local name = o and o.state == "accepted" and W.Str(o.buyerName)
	if not name or #name > 60 or name:find("^%s") or name:find("[%c|;/\\%[%]]") then return nil end
	return { macro = "/target " .. name }
end

local function buildMage(page, f)
	local p = CreateFrame("Frame", nil, page)
	p:SetAllPoints()
	status(p, f, W.L["Open: buyers can order from you. Closed: nobody sees you."], function(to)
		if W.InCombat() then note(W.L["After combat"])
		elseif to == "closed" then Eats.SetDelivering(false)
		elseif not Eats.CanDeliver() then note(W.L["Learn Conjure Water or Conjure Food to deliver."])
		elseif Eats.SignedUp() or Eats.SignUp() then Eats.SetDelivering(true) end
	end)
	adverts(p, f, "WarDashFoodAdvertButton", function() return Eats.AdvertPlan() end)

	local feeLabel = KitMod.label(p, W.L["Fee per order"], 8, -14)
	p.fee = KitMod.edit(p, 80, function(typed)
		local copper = W.ParseMoney(typed)
		if copper then Eats.SetFee(copper) else note(W.L["Type a price like 1g 50s."]) end
		Win.Refresh()
	end)
	p.fee:SetPoint("LEFT", feeLabel, "RIGHT", 10, 0)
	p.invites = KitMod.check(p, W.L["Invite my buyers so we can find each other"], nil, function(on) Eats.SetInviteOn(on) Win.Refresh() end)
	p.invites:SetPoint("LEFT", p, "TOPLEFT", 226, -14)

	p.stock = text(p)
	p.stock:SetPoint("LEFT", p, "TOPLEFT", 8, -40)
	p.stock:SetWidth(660)
	-- the game does not always say what is in the bags: then the Mage says it
	p.water = KitMod.check(p, W.L["Water ready"], W.L["No conjured items were found in your bags. Tick what you can hand over now, and buyers see it."], function(on) Eats.SetReady("water", on) Win.Refresh() end)
	p.water:SetPoint("LEFT", p, "TOPLEFT", 226, -40)
	p.food = KitMod.check(p, W.L["Food ready"], W.L["No conjured items were found in your bags. Tick what you can hand over now, and buyers see it."], function(on) Eats.SetReady("food", on) Win.Refresh() end)
	p.food:SetPoint("LEFT", p.water, "RIGHT", 110, 0)

	local low = CreateFrame("Frame", nil, p)
	low:SetPoint("TOPLEFT", 0, -60)
	low:SetPoint("BOTTOMRIGHT")
	p.list = List.Make(low, {
		{ label = W.L["Buyer"], w = 150, sort = "who", text = function(r) return r.who end },
		{ label = W.L["Order"], w = 200, sort = "what", text = function(r) return r.what end },
		{ label = W.L["Location"], w = 120, sort = "zone", text = function(r) return r.zone end },
		{ label = W.L["Fee"], w = 76, sort = "fee", right = true, text = function(r) return money(r.fee) end },
		{ label = W.L["Status"], w = 110, sort = "status", text = function(r) return r.status end },
	}, st.orders, { pick = function(r) st.orderId = r.key end, changed = Win.Refresh })

	local function act(fn) return function()
		local o = pickedOrder()
		if W.InCombat() then note(W.L["After combat"]) elseif o then fn(o) end
		Win.Refresh()
	end end
	p.no = KitMod.button(p, "", 100, act(function(o) if o.state == "waiting" then Eats.DeclineOrder(o.id) else Eats.CancelOrder(o.id, "c") end end))
	p.yes = KitMod.button(p, W.L["Accept"], 100, act(function(o) Eats.AcceptOrder(o.id) end))
	p.target = KitMod.button(p, W.L["Target Buyer"], 110, act(function() end))
	SecureMod.Cover("WarDashTargetButton", p.target, targetMacro, Win.Refresh)
	p.invite = KitMod.button(p, W.L["Invite Buyer"], 110, act(function(o) Eats.InviteBuyer(o.id) end))
	Win.Bar({ p.no, p.yes, p.target, p.invite })
	return p
end

local function drawMage(p)
	local on, delivering = Eats.IsOn(), false
	if on then delivering = Eats.Delivering() end
	p.open.Draw(delivering and "open" or "closed", delivering and Eats.PauseReason() and "paused" or nil)
	p.open:SetEnabled(on)
	p.advert:SetEnabled(delivering)
	p.where.Draw()
	p.fee.Sync(on and W.Money(Eats.Fee()) or "")
	p.fee:SetEnabled(on)
	p.invites:SetChecked(on and Eats.InviteOn())
	p.invites.Allow(on)
	local s = on and Eats.Stock() or { byHand = false }
	for _, k in ipairs({ "water", "food" }) do
		p[k]:SetShown(s.byHand)
		p[k]:SetChecked(s.byHand and Eats.Ready(k))
	end
	local parts = {}
	for i = #(s.rows or {}), 1, -1 do parts[#parts + 1] = ("%s x%d"):format(Eats.ItemName(s.rows[i].id) or "?", s.rows[i].count) end
	p.stock:SetText(s.byHand and W.L["You can hand over now:"] or #parts > 0 and W.Lf("In your bags: %s", table.concat(parts, ", ")) or "")
	local o = on and pickedOrder() or nil
	local rows = on and Mod.OrderRows() or {}
	p.list.Set(rows, o and o.id, not on and W.L["Food and water deliveries are turned off."] or delivering and W.L["No orders yet. They appear here."]
		or W.L["Set your fee, then switch to Open. Buyers see you in Provisions."],
		not on and { W.L["Turn On Deliveries"], function() Eats.SetOn(true) Win.Refresh() end } or nil)
	local waiting, accepted = o ~= nil and o.state == "waiting", o ~= nil and o.state == "accepted"
	p.yes:SetShown(waiting)
	p.no:SetShown(o ~= nil)
	p.no:SetText(waiting and W.L["Decline"] or W.L["Can't Deliver"])
	p.target:SetShown(accepted)
	local block = accepted and Eats.InviteBlock(o.id)
	p.invite:SetShown(accepted and (block == nil or block == "combat"))
	if accepted then return Eats.Refused(o.id) and W.L["The game refused the trade. Move closer and try again."] or Eats.ByHandText(o) end
	if delivering and Eats.PauseReason() then return W.L["Delivering is paused while you are Away."] end
	return delivering and W.Lf("Listed: delivery for %s.", money(Eats.Fee())) or on and W.L["Buyers can't see you until you switch to Open."] or ""
end

---------------------------------------------------------------------------
-- A Mage's portals
---------------------------------------------------------------------------

local function portalStatus(o)
	if o.state == "waiting" then return W.L["Waiting for you"] end
	if o.openAt then return W.L["Portal opened"] end
	if not W.InGroupWith(o.key) then return o.full and W.L["Paid, not in your group"] or W.L["Not in your group yet"] end
	return o.full and W.L["Paid"] or W.L["Here, not paid"]
end

function Mod.PortalRows(sort)
	local out = {}
	for i, o in ipairs(P.Orders()) do
		out[i] = { key = o.id, n = i, who = W.ShowName(o.name, "rider", "as"), place = W.PlaceLabel(o.city.place), price = o.price, status = portalStatus(o), grey = o.openAt ~= nil }
	end
	return List.Sort(out, sort or st.portals)
end

local function pickedPortal()
	local o = P.Order(st.portalId) or P.Orders()[1]
	st.portalId = o and o.id or nil
	return o
end
local function castPlan()
	local o = pickedPortal()
	local macro = o and P.CastMacro(o.id)
	return macro and { macro = macro } or nil
end
local INVITE_WHY = W.LWords(function() return {
	combat = W.L["After combat"], instance = W.L["Not from inside an instance."], blocked = W.L["The game refused the invite. Invite them yourself."],
	group = W.L["Your group is full, or you don't lead it."],
} end)

local function buildPortals(page, f)
	local p = CreateFrame("Frame", nil, page)
	p:SetAllPoints()
	status(p, f, W.L["Open: buyers can order from you. Closed: nobody sees you."], function(to)
		if not P.SetOn(to == "open") then note(#P.Known() == 0 and W.L["You haven't learned a portal yet. Mages can from level 40."] or W.L["Tick at least one city."]) end
	end)
	adverts(p, f, "WarDashPortalAdvertButton", function() return P.AdvertPlan() end)
	local label = KitMod.label(p, W.L["Price per player"], 8, -14)
	KitMod.label(p, W.L["Cities"], 8, -40)
	p.price = KitMod.edit(p, 80, function(typed)
		local copper = W.ParseMoney(typed)
		if copper then note(W.Lf("Your price is %s.", W.Money(P.SetPrice(copper)))) else note(W.L["Type a price like 1g 50s."]) end
		Win.Refresh()
	end)
	p.price:SetPoint("LEFT", label, "RIGHT", 10, 0)
	p.cities = {}
	for i = 1, 3 do
		local c
		c = KitMod.check(p, "", nil, function(on) P.SetOffered(c.code, on) Win.Refresh() end)
		c:SetPoint("LEFT", p, "TOPLEFT", 68 + (i - 1) * 150, -40)
		p.cities[i] = c
	end
	p.info = text(p)
	p.info:SetPoint("LEFT", p, "TOPLEFT", 230, -14)
	p.info:SetWidth(440)

	local low = CreateFrame("Frame", nil, p)
	low:SetPoint("TOPLEFT", 0, -60)
	low:SetPoint("BOTTOMRIGHT")
	p.list = List.Make(low, {
		{ label = W.L["Buyer"], w = 190, sort = "who", text = function(r) return r.who end },
		{ label = W.L["Portal to"], w = 160, sort = "place", text = function(r) return r.place end },
		{ label = W.L["Price"], w = 106, sort = "price", right = true, text = function(r) return money(r.price) end },
		{ label = W.L["Status"], w = 200, sort = "status", text = function(r) return r.status end },
	}, st.portals, { pick = function(r) st.portalId = r.key end, changed = Win.Refresh })

	local function act(fn) return function()
		local o = pickedPortal()
		if W.InCombat() then note(W.L["After combat"]) elseif o then fn(o) end
		Win.Refresh()
	end end
	p.no = KitMod.button(p, "", 100, act(function(o) P.Remove(o.id) end))
	p.yes = KitMod.button(p, W.L["Accept"], 100, act(function(o) P.Accept(o.id) end))
	p.cast = KitMod.button(p, W.L["Open Portal"], 110, act(function(o)
		if not W.InGroupWith(o.key) then note(W.L["Only your group can use the portal: invite them first."]) end
	end))
	SecureMod.Cover("WarDashPortalButton", p.cast, castPlan, Win.Refresh, function() return castPlan() ~= nil end)
	p.paid = KitMod.button(p, W.L["Mark Paid"], 90, act(function(o) P.MarkPaid(o.id) end))
	p.invite = KitMod.button(p, W.L["Invite"], 80, act(function(o)
		local ok, why = P.Invite(o.id)
		if not ok then note(INVITE_WHY[why or ""] or INVITE_WHY.blocked) end
	end))
	Win.Bar({ p.no, p.yes, p.cast, p.paid, p.invite })
	return p
end

local function drawPortals(p)
	local on, known, runes = P.On(), {}, P.Runes()
	for _, c in ipairs(P.Known()) do known[c.code] = true end
	p.open.Draw(on and "open" or "closed", on and P.Paused() and "paused" or nil)
	p.open:SetEnabled(on or #P.Known() > 0)
	p.advert:SetEnabled(on)
	p.where.Draw()
	p.price.Sync(W.Money(P.Price()))
	local i = 0
	for _, c in ipairs(P.CITIES) do
		if P.City(c.code) then
			i = i + 1
			local box = p.cities[i]
			box.code = c.code
			box.Say(W.PlaceLabel(c.place))
			box.Allow(known[c.code] == true)
			box:SetChecked(known[c.code] == true and P.Offered(c.code))
		end
	end
	for n = 1, 3 do p.cities[n]:SetShown(n <= i) end
	local trouble, paused = on and ownTrouble(), on and P.Paused()
	p.info:SetText(trouble or paused == "runes" and W.L["Paused: you have no Rune of Portals."] or paused == "instance" and W.L["Paused while you're in an instance."]
		or paused == "flight" and W.L["Paused while you're flying."] or runes and W.Lf("Runes of Portals: %d. Each portal takes one.", runes) or "")
	local o = pickedPortal()
	p.list.Set(Mod.PortalRows(), o and o.id, on and W.L["No orders yet. They appear here."] or #P.Known() == 0 and W.L["You haven't learned a portal yet. Mages can from level 40."]
		or W.L["Set your price, tick your cities and switch to Open. Only players with WarDash see portals."])
	local waiting, accepted = o ~= nil and o.state == "waiting", o ~= nil and o.state == "accepted"
	p.yes:SetShown(waiting)
	p.no:SetShown(o ~= nil)
	p.no:SetText(waiting and W.L["Decline"] or o and o.openAt and W.L["Done"] or W.L["Cancel Order"])
	p.cast:SetShown(accepted)
	p.paid:SetShown(accepted and not o.full)
	p.invite:SetShown(accepted and not W.InGroupWith(o.key))
	if accepted then
		local who = W.ShowName(o.name, "rider", "as")
		if o.openAt then return W.Lf("Portal opened for %s.", who) end
		if not W.InGroupWith(o.key) then return W.Lf("Waiting for %s to join your group.", who) end
		return o.full and W.Lf("%s paid. Open the portal when they're beside you.", who) or W.Lf("%s owes %s. Trade before you open the portal.", who, money(o.price - o.paid))
	end
	if waiting then return W.Lf("%s wants a portal to %s.", W.ShowName(o.name, "rider", "as"), W.PlaceLabel(o.city.place)) end
	return on and W.Lf("Listed: portals for %s, from %s.", W.Money(P.Price()), W.PlaceLabel((W.DestHere()))) or #P.Known() > 0 and W.L["Buyers can't see you until you switch to Open."] or ""
end

---------------------------------------------------------------------------
-- Everybody else: the crew they click for
---------------------------------------------------------------------------

local function buildOther(page)
	local p = CreateFrame("Frame", nil, page)
	p:SetAllPoints()
	p.text = text(p, "GameFontHighlight", "CENTER")
	p.text:SetWordWrap(true)
	p.text:SetPoint("CENTER")
	p.text:SetWidth(460)
	p.leave = KitMod.button(p, W.L["Leave Crew"], 110, function() DR.LeaveCrew() Win.Refresh() end)
	Win.Bar({ p.leave })
	return p
end

local function drawOther(p)
	local captain = DR.char().captain
	p.leave:SetShown(captain ~= "")
	p.text:SetText(captain ~= "" and W.Lf("You click portals for %s. Their group invites are accepted for you.", W.ShowName(captain, "driver", "full"))
		or W.L["Warlocks can sell summons here. Mages can sell portals and deliver food and water."])
	return ""
end

local function which()
	if DR.char().captain ~= "" then return "other" end
	if DR.IsWarlock() then return "sell" end
	if not Eats.IsMage() then return "other" end
	return W.Char().sellPortals == true and "portals" or "mage"
end
function Mod.ShowPortals(on)
	W.Char().sellPortals = on == true or nil
	Win.Dirty()
end

Win.Page({ id = "services", label = W.L["My Services"], icon = "INV_Misc_Coin_01",
	build = function(page, f)
		page.sell, page.mage, page.portals, page.other = buildSell(page, f), buildMage(page, f), buildPortals(page, f), buildOther(page)
		-- a Mage sells two things
		page.sells = KitMod.switch(page, f, { { "mage", W.L["Food and Water"] }, { "portals", W.L["Portals"] } }, function(id) Mod.ShowPortals(id == "portals") Win.Refresh() end, 182)
		page.food, page.gates = page.sells.buttons[1], page.sells.buttons[2]
	end,
	draw = function(page)
		local w = which()
		for _, k in ipairs({ "sell", "mage", "portals", "other" }) do page[k]:SetShown(k == w) end
		page.sells.SetShown(w == "mage" or w == "portals")
		page.sells.Sync(w)
		if w == "portals" then return drawPortals(page.portals) end
		if w == "sell" then return drawSell(page.sell) end
		if w == "mage" then return drawMage(page.mage) end
		return drawOther(page.other)
	end })
Mod.which = which

---------------------------------------------------------------------------
-- A Warlock asks this player to click portals
---------------------------------------------------------------------------

StaticPopupDialogs["WARDASH_CREW"] = {
	text = "%s", button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = false, preferredIndex = 3,
	OnAccept = function(_, from) W.Safe("crew offer", DR.AnswerOffer, from, true) end,
	OnCancel = function(_, from, reason) if reason == "clicked" then W.Safe("crew offer", DR.AnswerOffer, from, false) end end,
}
W.Listen("DRIVE_OFFER", function(from, service)
	local who = W.ShowName(from, "driver", "full")
	local line = service == "raid" and W.Lf("Summon for %s's raid?", who)
		or W.Lf("Join %s's summoning crew? You'll get a call to click the portal, and their group invites are accepted for you.", who)
	if DR.BlockEntry(W.Key(from)) then line = line .. "\n\n" .. W.Lf("%s is on your blocked list. Yes takes them off it.", who) end
	W.AfterCombat(function() StaticPopup_Show("WARDASH_CREW", line, nil, from) end)
	W.Sound("found")
end)
