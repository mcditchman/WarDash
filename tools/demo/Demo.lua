-- Made-up players and money for every screen, and a small panel that sets each one up for a screenshot.
local _, W = ...
local DR, Eats, P, UI = W.Drive, W.Eats, W.Portals, W.UI
local KitMod, Win, Travel, Provisions = W.Mod("UI.Kit"), W.Mod("UI.Window"), W.Mod("UI.Travel"), W.Mod("UI.Provisions")
local Ride, Services, History, Own = W.Mod("UI.Ride"), W.Mod("UI.Services"), W.Mod("UI.History"), W.Mod("Net.Own")
local G, S = 10000, 100
local now = GetTime
local function yes() return true end
local function no() return false end
local function nothing() end
W.demoRole = "warlock"

local horde = UnitFactionGroup("player") == "Horde"
local CITY = horde and { "o", "u", "t", "Orgrimmar", "Undercity" } or { "s", "i", "d", "Stormwind", "Ironforge" }
local RULES = "US-PvE"
W.RulesetSure, W.RulesetKnown = function() return RULES end, function() return RULES end
W.OnNetwork, W.Ping, Own.Ask, Own.Online, Own.Trouble = yes, yes, yes, yes, nothing

---------------------------------------------------------------------------
-- Travel
---------------------------------------------------------------------------

local LOCKS = { -- name, place, price, summons done, average seconds, state, waiting, unconfirmed
	{ "Doris Doomcall", "Ratchet", 60 * S, 1284, 74 }, { "Grim Taxiclaw", "Booty Bay", 75 * S, 412, 88 }, { "Ritual Randy", "Gadgetzan", 80 * S, 967, 81 },
	{ "Summon Sally", "Blackrock Mountain", 1 * G, 2310, 69 }, { "Felix Felfare", "Everlook", 1 * G + 20 * S, 158, 102 }, { "Imp Express", "Blackrock Mountain", 1 * G + 25 * S, 733, 77, "open", 2 },
	{ "Vex Voidcab", "Light's Hope Chapel", 1 * G + 50 * S, 540, 90 }, { "Shardy McShard", "Ratchet", 35 * S, 21, 118 }, { "Nether Ned", "Cenarion Hold", 1 * G + 40 * S, 88, 95 },
	{ "Hexa Hopper", "Booty Bay", 90 * S, 305, 84, "open", 1 }, { "Portly Pete", "Azshara", 2 * G, 46, 121 }, { "Gloom Gladys", "Everlook", 1 * G + 10 * S, nil, nil, "open", 0, true },
	{ "Soulstone Sue", "Blackrock Mountain", 90 * S, 1502, 72, "busy", 3 }, { "Banish Barry", "Gadgetzan", 70 * S, 264, 93, "paused" },
}
local function fillDrivers()
	for _, r in ipairs(LOCKS) do
		local key = W.Key(r[1])
		W.drivers[key] = W.drivers[key] or { key = key, name = r[1], dest = r[2], price = r[3], rank = r[4], avgSummon = r[5], state = r[6] or "open", queue = r[7] or 0, ahead = 0,
			told = r[8], seats = 4, team = 3, heard = now() + 1e6 }
	end
end
local sorted = W.DriversSorted
W.DriversSorted = function() fillDrivers() return sorted() end -- (the engine drops who isn't heard from)
local GATES = { { "Portia Gateway", { 1, 2 }, 50 * S, 4, true }, { "Blinky Bill", { 3 }, 65 * S, 4, true }, { "Arcane Annie", { 1, 3 }, 80 * S, 5, false } }
local sellers = {}
for _, g in ipairs(GATES) do
	local key, offered = W.Key(g[1]), {}
	for _, i in ipairs(g[2]) do offered[CITY[i]] = true end
	sellers[key] = { key = key, name = g[1], addr = g[1], from = CITY[g[4]], map = 0, offered = offered, price = g[3], state = "open", queue = 0, near = g[5], at = now() }
end
P.Sellers = function() return sellers end
P.Offer = function(key, code) local s = sellers[key or ""] if s and s.offered[code or ""] then return s, P.City(code) end end
P.Near = function(s) return s.near end

---------------------------------------------------------------------------
-- The trip window: every step of a summon, then of a portal
---------------------------------------------------------------------------

local ride, mine, joined = nil, nil, false
local SUMMON = { { "requesting" }, { "accepted", 3 }, { "accepted", 1 }, { "invited" }, { "ingroup" }, { "portal" }, { "arrived" }, { "done" }, { "declined" } }
local GATE = { { "asking" }, { "accepted" }, { "accepted", true }, { "accepted", true, true }, { "done", true, true } }
local at = 0
local function holdRide() if W.ride ~= ride then W.ride = ride end end
local function stepRide(i)
	local s = SUMMON[i]
	ride.state, ride.position, ride.at, ride.acceptedAt = s[1], s[2], now(), i > 1 and i < #SUMMON and now() or nil
	ride.paid = s[1] == "done" and ride.price or nil
	W.ride = ride
	W.Fire("RIDE", ride)
end
local function startRide(key)
	local d = W.drivers[key]
	mine, at = nil, 1
	ride = { id = "demo", driver = d.name, driverKey = key, dest = d.dest, price = d.price }
	stepRide(1)
end
local function stepGate(i)
	local s = GATE[i]
	mine.state, joined, mine.full, mine.at = s[1], s[2] == true, s[3] == true, now()
	mine.joined, mine.paid, mine.openAt = joined, mine.full and mine.price or 0, mine.full and now() or nil
	W.Fire("PORTALS", "order", mine.id)
end
local function startGate(key, code)
	local s, city = P.Offer(key, code)
	ride, W.ride, at = nil, nil, 1
	mine = { id = "demo", key = key, name = s.name, city = city, price = s.price, from = s.from }
	stepGate(1)
	return mine
end
W.InGroupWith = function() return joined end
W.InGroup = no
W.RequestRide = function(key) if W.drivers[key] then startRide(key) return ride end end
W.CancelRide = function() ride, W.ride = nil, nil W.Fire("RIDE", nil) return true end
W.ClearRide = function() ride, W.ride = nil, nil W.Fire("RIDE", nil) end
local rideView = UI.Ride
UI.Ride = function() holdRide() return rideView() end
P.Mine = function() return mine end
P.Live = function() return mine ~= nil and (mine.state == "asking" or mine.state == "accepted") end
P.Request, P.Cancel = startGate, function() mine = nil W.Fire("PORTALS", "order") return true end

---------------------------------------------------------------------------
-- Provisions
---------------------------------------------------------------------------

local MAGES = {}
for i, m in ipairs({ { "Crumbs McBiscuit", 15, 120, 80, true }, { "Aqua Annette", 10, 200, 0, false }, { "Loaf Larry", 20, 60, 140, true }, { "Evian Everfrost", 25, 160, 160, false },
	{ "Mana Marge", 30, 40, 40, true }, { "Muffin Merle", 12, 0, 100, false }, { "Sir Sips", 18, 80, 20, false } }) do
	MAGES[i] = { key = W.Key(m[1]), name = m[1], fee = m[2] * S, water = m[3], food = m[4], sameZone = m[5], at = now(), age = 0, maxWater = 7, maxFood = 7 }
end
local order
local ZONES = { [101] = "Blasted Lands", [102] = "Tanaris", [103] = "Winterspring", [104] = "Eastern Plaguelands" }
for i, m in ipairs(MAGES) do m.map = not m.sameZone and 100 + (i % 4) + 1 or nil end
local OrderMod = W.Mod("Eats.Order")
OrderMod.zoneName = function(map) return ZONES[map] or "Tanaris" end
Eats.IsOn, Eats.Built, Eats.State, Eats.AskMages = yes, yes, function() return "on" end, nothing
Eats.MyLevel = function() return 60 end
Eats.Couriers = function() return MAGES end
Eats.MyOrder = function() return order end
Eats.TradeWarning = nothing
Eats.PlaceOrder = function(key, rows, fee)
	for _, m in ipairs(MAGES) do if m.key == key then order = { id = "food", role = "buyer", state = "waiting", mageName = m.name, fee = fee, rows = rows, items = rows, at = now() } end end
	return "food"
end
Eats.GotIt = function() order = nil end

---------------------------------------------------------------------------
-- My Services
---------------------------------------------------------------------------

DR.IsWarlock = function() return W.demoRole == "warlock" end
Eats.IsMage = function() return W.demoRole == "mage" end
DR.Class = function() return W.demoRole == "mage" and "MAGE" or "WARLOCK" end
local open, riders = true, {}
for i, r in ipairs({ { "Lost Leeroy", "waiting", 1 * G, 0, 96 }, { "Mapless Mary", "invited", 1 * G, 0, 41 }, { "Weary Walter", "queued", 1 * G, 0, 28 }, { "Tardy Tess", "queued", 1 * G, 0, 12 } }) do
	local key = W.Key(r[1])
	riders[i] = { key = key, name = r[1], state = r[2], price = r[3], paid = r[4], at = now() - r[5], waited = r[5], order = i }
end
-- the page finds the rider that was clicked by key; the engine, which goes through the whole table, sees nobody it could drop
setmetatable(DR.customers, { __index = function(_, key) for _, c in ipairs(riders) do if c.key == key then return c end end end })
local crew = { { me = true, here = true, name = "You", key = "me" }, { name = "Clicky Clara", key = "clicky clara", here = true }, { name = "Pushy Paul", key = "pushy paul", here = true } }
DR.Sorted = function() return riders end
DR.Crew = function() return crew end
DR.IsOpen = function() return open end
DR.SetOpen = function(on) open = on return true end
DR.CrewShort, DR.CrewStops, DR.AutoPauseReason, DR.ClickInvites = no, no, nothing, yes
DR.Readiness = function() return {} end
DR.Changed, DR.Invite = nothing, nothing
DR.MarkPaid = function(c) c.state = "paid" end
DR.Do = function(_, name) for i, c in ipairs(riders) do if c.name == name then table.remove(riders, i) break end end end
-- (a click on Advertise shows what it would say, and posts nothing)
local AD = { { "yell", "Yell" }, { "say", "Say" }, { "general", "General" }, { "trade", "Trade" }, { "services", "Services" }, { "lookingforgroup", "LFG" } }
local ticks, said = { yell = true, general = true, trade = true }, nil
W.Adverts.List = function()
	local out = {}
	for i, a in ipairs(AD) do out[i] = { id = a[1], label = a[2], on = ticks[a[1]] == true, here = true, name = a[2] } end
	return out
end
W.Adverts.Set = function(id, on) ticks[id] = on or nil end
W.Adverts.Next = function()
	local at = 0
	for i, a in ipairs(AD) do if a[1] == said then at = i end end
	for n = 1, #AD do local a = AD[(at + n - 1) % #AD + 1] if ticks[a[1]] then return { id = a[1], label = a[2] } end end
	return nil, "none"
end
W.Adverts.Posted = function(plan) said = plan.id end
W.AdvertPlan = function() return W.Adverts.Next() end

local delivering, orders = true, {}
Eats.CanDeliver, Eats.SignedUp, Eats.SignUp, Eats.PauseReason, Eats.InviteBlock, Eats.Refused = yes, yes, yes, nothing, nothing, no
Eats.Delivering, Eats.SetDelivering = function() return delivering end, function(on) delivering = on end
Eats.Stock = function() return { water = 120, food = 80, byHand = false, rows = { { id = Eats.ITEMS.food[7], kind = "food", count = 80 }, { id = Eats.ITEMS.water[7], kind = "water", count = 120 } } } end
Eats.AdvertPlan = function() return W.Adverts.Next() end
for i, o in ipairs({ { "Parched Pam", 3, 0, 102, "waiting" }, { "Hungry Hugo", 0, 4, 101, "waiting" }, { "Dusty Dan", 2, 0, 102, "waiting" } }) do
	local rows = {}
	if o[2] > 0 then rows[#rows + 1] = { item = Eats.ITEMS.water[7], stacks = o[2] } end
	if o[3] > 0 then rows[#rows + 1] = { item = Eats.ITEMS.food[7], stacks = o[3] } end
	orders[i] = { id = "order" .. i, role = "mage", state = o[5], buyerName = o[1], key = W.Key(o[1]), map = o[4], fee = 15 * S, rows = rows, items = rows, at = now() }
end
Eats.Offers = function() return orders end
Eats.Order = function(id) for _, o in ipairs(orders) do if o.id == id then return o end end end
Eats.AcceptOrder = function(id) Eats.Order(id).state = "accepted" end
Eats.InviteBuyer = nothing
local function dropOrder(id)
	if order and order.id == id then order = nil end
	for i, o in ipairs(orders) do if o.id == id then table.remove(orders, i) break end end
end
Eats.CancelOrder, Eats.DeclineOrder = dropOrder, dropOrder

local gating, gates = true, {}
local GATE_CODES = { CITY[1], CITY[2], CITY[1] }
for i, o in ipairs({ { "Homesick Hal", "accepted", true, true }, { "Speedy Steve", "accepted", true, false }, { "Bags Bettina", "waiting", false, false } }) do
	gates[i] = { id = "gate" .. i, name = o[1], buyer = o[1], key = W.Key(o[1]), city = P.City(GATE_CODES[i]), price = 50 * S, state = o[2], full = o[4], paid = o[4] and 50 * S or 0, there = o[3] }
end
P.Known = function() local out = {} for _, c in ipairs(P.CITIES) do if P.City(c.code) then out[#out + 1] = c end end return out end
P.On, P.SetOn = function() return gating end, function(on) gating = on return true end
P.AdvertPlan = function() return W.Adverts.Next() end
P.Paused, P.Runes = nothing, function() return 18 end
P.Orders = function() return gates end
P.Order = function(id) for _, o in ipairs(gates) do if o.id == id then return o end end end
P.Accept = function(id) local o = P.Order(id) o.state, o.there = "accepted", true end
P.MarkPaid = function(id) local o = P.Order(id) o.full, o.paid = true, o.price end
P.Remove = function(id) for i, o in ipairs(gates) do if o.id == id then table.remove(gates, i) break end end end
P.Invite, P.CastMacro = yes, nothing
local groupWith = W.InGroupWith
W.InGroupWith = function(key)
	for _, o in ipairs(gates) do if o.key == key then return o.there end end
	return groupWith(key)
end

---------------------------------------------------------------------------
-- What is saved in the real addon: prices, favourites, history (here: gone at /reload)
---------------------------------------------------------------------------

local function fillSaved()
	local db, t = W.db, time()
	db.minimapHidden, db.streamHide = true, nil
	W.Char().price, W.Char().dest = 1 * G, "Blackrock Mountain"
	DR.char().price, DR.char().dest, DR.char().paused = 1 * G, "Blackrock Mountain", false
	DR.session = { rides = 7, copper = 7 * G + 50 * S }
	Eats.SetFee(15 * S)
	P.SetPrice(50 * S)
	if not W.IsFav(W.Key("Summon Sally")) then W.ToggleFav(W.Key("Summon Sally")) end
	for _, name in ipairs({ "Portia Gateway", "Crumbs McBiscuit" }) do if not KitMod.favMage(W.Key(name)) then KitMod.toggleMage(W.Key(name)) end end
	local H, D = 3600, 86400
	db.rides, db.totals, db.deals, db.dealTotals = {}, nil, {}, {}
	for _, r in ipairs({ { 9 * D, "Grim Taxiclaw", "Booty Bay", 75 }, { 6 * D, "Ritual Randy", "Gadgetzan", 80 }, { 3 * D, "Vex Voidcab", "Light's Hope Chapel", 150 },
		{ D, "Summon Sally", "Blackrock Mountain", 100 }, { 2 * H, "Doris Doomcall", "Ratchet", 60 } }) do
		W.AddTrip({ at = t - r[1], driver = r[2], driverKey = W.Key(r[2]), dest = r[3], price = r[4] * S })
	end
	for _, r in ipairs({ { 8 * D, "food", "Aqua Annette", "Tanaris", 10 }, { 4 * D, "portal", "Blinky Bill", P.City(CITY[3]).place, 65 }, { 5 * H, "portal", "Portia Gateway", CITY[5], 50 },
		{ 1 * H, "food", "Crumbs McBiscuit", "Tanaris", 15 } }) do
		W.AddDeal({ at = t - r[1], kind = r[2], who = r[3], dest = r[4], paid = r[5] * S })
	end
	local lines, sum = {}, 0
	for i, r in ipairs({ { 5 * D, "Lost Leeroy", 100 }, { 5 * D - 400, "Bags Bettina", 100 }, { 2 * D, "Weary Walter", 110 }, { D - 900, "Dusty Dan", 100 }, { 4 * H, "Tardy Tess", 100 }, { 3 * H, "Mapless Mary", 120 } }) do
		lines[i], sum = ("%d,%d,%s,%s,t,%d"):format(t - r[1], r[3] * S, r[2], "Blackrock Mountain", 100 * S), sum + r[3] * S
	end
	DR.db.log = type(DR.db.log) == "table" and DR.db.log or {}
	DR.db.log.rides = lines
	DR.db.stats.rides, DR.db.stats.copper = #lines, sum
end

---------------------------------------------------------------------------
-- The panel: one button per picture; Trip and My Services go to their next picture with every click
---------------------------------------------------------------------------

local sells, panel = 0, nil
W.Mod("UI.Services").state.rider = riders[1].key -- (also when the page is opened by its tab)
local SELL = { { "warlock", false }, { "mage", false }, { "mage", true } }
local function tab(id) Ride.Close() Win.Show(id) Win.Refresh() end
local SHOTS = {
	{ "Travel", function() ride, W.ride, mine = nil, nil, nil Travel.Filter(nil) Travel.Select(W.Key("Doris Doomcall")) tab("travel") end },
	{ "Provisions", function()
		order = nil
		tab("provisions")
		Provisions.SelectMage(W.Key("Crumbs McBiscuit"))
		Provisions.state.water, Provisions.state.food = 3, 1
		Win.Refresh()
	end },
	{ "Trip (next step)", function()
		Win.Toggle(false)
		if ride and at < #SUMMON then at = at + 1 stepRide(at)
		elseif ride then startGate(W.Key("Portia Gateway"), CITY[2])
		elseif mine and at < #GATE then at = at + 1 stepGate(at)
		else startRide(W.Key("Doris Doomcall")) end
		Ride.Open()
	end },
	{ "My Services (next)", function()
		sells = sells % #SELL + 1
		for _, c in ipairs(riders) do c.at = now() - c.waited end
		W.demoRole = SELL[sells][1]
		Services.ShowPortals(SELL[sells][2])
		Services.state.rider = riders[1] and riders[1].key
		tab("services")
	end },
	{ "History", function() History.state.side, History.state.kind = "all", nil tab("history") end },
	{ "Settings", function() tab("settings") end },
}
W.DemoShots = SHOTS
function W.DemoPanel()
	if panel then return panel:SetShown(not panel:IsShown()) end
	panel = CreateFrame("Frame", "Panel", UIParent, "ButtonFrameTemplate")
	panel:SetSize(190, 80 + #SHOTS * 26)
	panel:SetPoint("LEFT", UIParent, "LEFT", 30, 0)
	panel:SetFrameStrata("HIGH")
	panel:EnableMouse(true)
	panel:SetMovable(true)
	panel:SetClampedToScreen(true)
	panel:RegisterForDrag("LeftButton")
	panel:SetScript("OnDragStart", panel.StartMoving)
	panel:SetScript("OnDragStop", panel.StopMovingOrSizing)
	if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(panel) end
	panel:SetTitle("WarDash Demo")
	panel.buttons = {}
	for i, s in ipairs(SHOTS) do
		local b = KitMod.button(panel, s[1], 160, function() W.Safe("demo", s[2]) end)
		b:SetPoint("TOP", panel, "TOP", 0, -36 - (i - 1) * 26)
		b:SetFrameLevel(panel:GetFrameLevel() + 10)
		panel.buttons[i] = b
	end
	local line = KitMod.text(panel, "GameFontDisableSmall", "CENTER")
	line:SetPoint("BOTTOM", 0, 10)
	line:SetWidth(170)
	line:SetText("Nobody here is real")
	W.demoPanel = panel
end

W.OnLogin(function()
	fillSaved()
	fillDrivers()
	W.After(2, function()
		W.DemoPanel()
		W.DemoSay("every player and price in it is made up, and it can't message anyone. /wddemo hides or shows its panel.")
	end)
end)
