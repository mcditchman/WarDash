-- Logs in to the whole addon in a stand-in game (tools/game.lua) and uses the window as a player does: every tab, sorting, the
-- location filter, booking, cancelling, paying, ordering food, selling summons, delivering food, settings, and a fight.
-- Fails on any error WarDash catches and on any blocked call.
-- usage: lua5.1 tools/test_window.lua [addonDir] [tocName] [MAGE|WARLOCK|WARRIOR]
CLASS = arg[3] or "MAGE"
local G = dofile((arg[1] or ".") .. "/tools/game.lua")
local W, check, run = G.W, G.check, G.run
local chat, whispers = {}, {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) chat[#chat + 1] = t end }
UIErrorsFrame = { AddMessage = function() end }
local popups = {}
StaticPopup_Show = function(id, text, _, data) popups[#popups + 1] = { id = id, text = text, data = data } end
C_ChatInfo.SendAddonMessage = function(_, msg, how, to) whispers[#whispers + 1] = tostring(how) .. " " .. tostring(to) .. " " .. tostring(msg) return 0 end
local grown = false
UnitName = function(u) return ({ player = "Tester", party1 = grown and "Clicker" or nil, party2 = grown and "Helper" or nil })[u] end
UnitExists = function(u) return UnitName(u) ~= nil end
IsInGroup = function() return grown end
GetNumGroupMembers = function() return grown and 3 or 0 end
GetNumSubgroupMembers = function() return grown and 2 or 0 end
UnitIsGroupLeader = function(u) return u == "player" end
UnitInParty = function(u) return grown and UnitExists(u) end

G.event("ADDON_LOADED", "WarDash") G.event("PLAYER_LOGIN") G.event("PLAYER_ENTERING_WORLD", true, false)
run(3)
check("no missing modules", #W.CheckModules(), 0)
local Win, Travel = W.Mod("UI.Window"), W.Mod("UI.Travel")
local function picture(name, win) if PICTURE then PICTURE(name, win) end end -- (a drawing tool may set PICTURE)
local UI = W.UI

local function driver(name, dest, price, state, more)
	local d = { key = W.Key(name), name = name, price = price * 10000, state = state or "open", queue = 0, ahead = 0, seats = 4, team = 3, dest = dest, heard = G.now() + 1e6 }
	for k, v in pairs(more or {}) do d[k] = v end
	W.drivers[d.key] = d
	return d
end
local cheap = driver("Cheap Lock", "Ratchet", 2, "open", { rank = 40, avgSummon = 95 })
driver("Dear Lock", "Ratchet", 9) driver("Mid Lock", "Winterspring", 5, "open", { rank = 700 }) driver("Gad Lock", "Gadgetzan", 4)
driver("Busy Lock", "Ratchet", 1, "busy", { queue = 3 }) driver("Paused Lock", "Silithus", 1, "paused")
local function names(rows) local t = {} for i, r in ipairs(rows) do t[i] = r.key:match("^%S+") end return table.concat(t, " ") end

-- the table
local price = { key = "price", desc = false }
check("open only, cheapest first", names(Travel.Rows(nil, false, price)), "cheap gad mid dear")
check("busy and paused too", names(Travel.Rows(nil, true, price)), "busy paused cheap gad mid dear")
check("one place", names(Travel.Rows("Ratchet", false, price)), "cheap dear")
check("a zone holds its towns", names(Travel.Rows("Tanaris", false, price)), "gad")
check("most summons first, unknown last", names(Travel.Rows(nil, false, { key = "summons", desc = true })):sub(1, 9), "mid cheap")

-- the window
W.SlashCommand("") run(1)
local f = Win.frame
check("/wardash opens Travel", Win.IsShown() and Win.state.tab, "travel")
local function page(id) for i, t in ipairs(f.tabs) do if f.pages[i]:IsShown() then return f.pages[i] end end end
local travel = page()
check("the cheapest is the first row", travel.list.rows[1].cells[4]:GetText(), "Cheap Lock")
check("nothing picked: the button is off", travel.action:IsEnabled(), false)
local items = travel.where:Open()
local function line(it) return it.text .. "|" .. it.cells[1]:GetText() .. "|" .. it.cells[2]:GetText():gsub("|T.-|t", "g"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
check("the menu's columns are named", line(items.title), "Location|Offers|From")
check("all locations: every offer and the lowest price", line(items[1]), "All locations|4|2g")
check("a place, its offers and lowest price", line(items[3]), "Ratchet|2|2g")
check("one is picked", items[1].on and not items[3].on)
for _, it in ipairs(items) do
	if it.cells[1]:GetLeft() < it.row.fontString:GetRight() + 4 or it.cells[2]:GetLeft() < it.cells[1]:GetRight() + 4 then check("room in the menu row " .. it.text, false) end
end
picture("menu", items.frame)
items[3].pick() run(0.5)
check("the filter works", names(travel.list.data), "cheap dear")
check("and the network asks for that place first", UI.state.filter.place, "Ratchet")
check("the picked place is marked", travel.where:Open()[3].on)
travel.where:Open()[1].pick() run(0.5)
do -- a place where everybody is busy is grey, and a busy one's price isn't promised
	local by = {}
	for _, p in ipairs(Travel.Places(true)) do by[p.dest] = p end
	check("the price is one you can ask for", by.Ratchet.n .. " " .. by.Ratchet.price .. " " .. tostring(by.Ratchet.open), "3 20000 true")
	check("a place with only a paused one", by.Silithus.n .. " " .. tostring(by.Silithus.open), "1 false")
end

-- favourites: a click on the star, first in every order, saved apart for Mages
do
	local function star(key)
		for _, row in ipairs(travel.list.rows) do if row.item and row.item.key:match("^" .. key) then row.cells[1]:Click() run(0.5) return end end
	end
	star("dear")
	check("a star makes a favourite", W.IsFav("Dear Lock"), true)
	check("which is first, though dearer", names(travel.list.data), "dear cheap gad mid")
	check("its star is lit, the others are dim", travel.list.rows[1].cells[1].icon:GetAlpha() .. " " .. travel.list.rows[2].cells[1].icon:GetAlpha(), "1 0.25")
	check("the star picks nobody", Travel.state.sel == nil)
	for _, key in ipairs({ "price", "who", "place", "summons" }) do
		for _, desc in ipairs({ true, false }) do check("first by " .. key, names(Travel.Rows(nil, false, { key = key, desc = desc })):match("^%S+"), "dear") end
	end
	W.SlashCommand("ratchet") run(0.5)
	check("/wardash <place> still picks the cheapest", Travel.state.sel.key, cheap.key)
	Travel.Filter(nil) Travel.state.sel = nil run(1) picture("stars", f)
	star("dear")
	check("a second click takes it off", tostring(W.IsFav("Dear Lock")) .. " " .. names(travel.list.data), "false cheap gad mid dear")
	W.Mod("UI.Kit").toggleMage("Some Mage")
	check("a favourite Mage is never asked for summons", W.IsFav("Some Mage") == false and W.Mod("UI.Kit").favMage("Some Mage"))
	W.Mod("UI.Kit").toggleMage("Some Mage")
	check("and off again", W.Mod("UI.Kit").favMage("Some Mage"), false)
end

-- what the text and buttons need fits where they stand
local function fits(what, p)
	local l, b, r, t = G.rect(f)
	for _, o in ipairs(G.all) do
		-- (a line of text hung on two places that are not level is stretched between them)
		if o:IsVisible() and o._kind == "FontString" and #o._pts > 1 then
			local _, y, _, y2 = G.rect(o)
			local a, b = o._pts[1], o._pts[2]
			local function level(q) local _, lo, _, hi = G.rect(q[2]) return lo and (q[3]:match("^TOP") and hi or q[3]:match("^BOTTOM") and lo or (lo + hi) / 2) + q[5] end
			if y and math.abs(level(a) - level(b)) > 1 then check(what .. ": the line \"" .. tostring(o._text) .. "\" hangs level", false) end
		end
		if o:IsVisible() and o._kind == "Button" and o._text and o._parent == p then
			local x, y, x2, y2 = G.rect(o)
			if x and (x < l - 1 or x2 > r + 1 or y < b - 1 or y2 > t + 1) then check(what .. ": " .. o._text .. " inside the window", false) end
		end
	end
	-- no two controls of the page lie on each other, and the status line ends before the buttons
	local on = {}
	for _, o in ipairs(G.all) do
		local control = o._kind == "Button" and o._text and (o._template == "UIPanelButtonTemplate" or o._template == "PanelTopTabButtonTemplate") or o._kind == "EditBox" or o._kind == "CheckButton" or o._kind == "DropdownButton"
		local up = o
		while up and up ~= f do up = up._parent end
		if (control or o == f.status) and up and o:IsVisible() then on[#on + 1] = o end
	end
	for i, a in ipairs(on) do
		local ax, ay, ax2, ay2 = G.rect(a)
		if a._kind == "CheckButton" and a.label then ax2 = ax2 + a.label:GetStringWidth() end
		for j = 1, #on do
			local q = on[j]
			local x, y, x2, y2 = G.rect(q)
			if i ~= j and ax and x and ax < x2 - 1 and x < ax2 - 1 and ay < y2 - 3 and y < ay2 - 3 then
				check(what .. ": " .. tostring(a._text or a.label and a.label._text or a._kind) .. " lies on " .. tostring(q._text or q._kind), false)
			end
		end
	end
end
for i, t in ipairs(f.tabs) do
	t:Click() run(1.2)
	check("tab " .. t._text .. " opens", f.pages[i]:IsShown() and f.lit == i)
	fits(t._text, f.pages[i])
	print("     " .. tostring(f.status:GetText()))
	picture(t._text:gsub("%W", ""), f)
end
check("the tabs fit under the window", f.tabs[#f.tabs]:GetRight() <= f:GetRight())
Win.Show("travel") run(0.5)

-- a click on a button that a secure one covers
local function press(name)
	local b = _G[name]
	if not (b and b:IsShown()) then return "not there" end
	b:Run("PreClick", "LeftButton", false)
	local macro = b._attr.macrotext
	b:Run("PostClick", "LeftButton", false)
	check("     macro emptied", b._attr.macrotext, "")
	return macro
end
travel.list.rows[1]:Click() run(0.5)
check("a picked row shows who, where and the price", f.status:GetText():match("^Cheap Lock: Ratchet for ") ~= nil)
cheap.price = 30000
check("a raised price asks nobody", press("WarDashRequestButton") .. tostring(W.ride), "nil")
check("and says so", f.status:GetText():match("^The price is now .* Click again to ask%.$") ~= nil)
run(2)
local macro = press("WarDashRequestButton")
check("the next click whispers the Warlock", macro:match("^/w Cheap") ~= nil) print("     " .. macro)
check("and asks", W.ride and W.ride.state, "requesting")
-- the small window takes over: every step of the ride, in words and ticks
local Ride = W.Mod("UI.Ride")
local r = Ride.frame
check("the small window opens and the big one closes", r and r:IsShown() and not Win.IsShown())
local function step()
	local v = Ride.View()
	local s = v and r.steps[v.cur]
	return (v and v.cur or "-") .. " " .. (s and s.text:GetText():gsub("|T.-|t", "") or "")
end
local function fitsSmall(what)
	local l, b, rr, t = G.rect(r)
	for _, o in ipairs(G.all) do
		local up = o
		while up and up ~= r do up = up._parent end
		if up and o:IsVisible() and (o._kind == "FontString" or o._kind == "Button") and o ~= r then
			local x, y, x2, y2 = G.rect(o)
			if x and y and (x < l - 1 or x2 > rr + 1 or y < b - 1 or y2 > t + 1) then check(what .. ": " .. tostring(o._text) .. " inside the small window", false) end
		end
	end
	local _, low = G.rect(r.say)
	local _, _, _, top = G.rect(r.action)
	check(what .. ": the text ends above the button", low >= top - 1)
end
check("asking", step() .. " / " .. r.say:GetText(), "2 Waiting for an answer / Asking Cheap Lock for a summon to Ratchet...")
check("a double-click on Request does not cancel", press("WarDashCancelButton"), "") check("     still asking", W.ride and W.ride.state, "requesting")
run(2) picture("ride", r) fitsSmall("asking")
local function to(state, more)
	W.ride.state = state
	for k, v in pairs(more or {}) do W.ride[k] = v end
	W.Fire("RIDE", W.ride) run(0.2)
	return step()
end
check("in line", to("accepted", { position = 3 }), "3 In line: 2 ahead of you") fitsSmall("in line")
check("next in line", to("accepted", { position = 1 }), "3 Wait for the group invite")
check("invited", to("invited"), "3 Accept the group invite")
check("in the group", to("ingroup"), "4 Wait for your summon")
check("being summoned", to("summoning"), "4 You're being summoned")
check("the summon is up", to("portal"), "4 Accept the summon") fitsSmall("the summon")
to("requesting", { position = false })

-- closed: the ride goes on, and the minimap button brings it back
Ride.Close() run(1)
check("closing it keeps the ride", W.ride.state, "requesting")
check("and leaves no secure button behind", _G.WarDashCancelButton:IsShown(), false)
_G.WarDashMinimapButton:Click() run(0.3)
check("the minimap button brings it back", r:IsShown() and not Win.IsShown())
_G.WarDashMinimapButton:Click() run(1.2)
check("and then opens the big window", Win.IsShown())
check("which says what goes on", f.status:GetText(), "Asking Cheap Lock for a summon to Ratchet...")
check("and shows the ride", travel.action:GetText() .. " " .. tostring(_G.WarDashRequestButton:IsShown()), "Show Ride false")
Ride.Close() travel.action:Click() run(0.3)
check("with its button", r:IsShown())
run(2)
macro = press("WarDashCancelButton")
check("cancel whispers too", macro:match("^/w Cheap.*cancel") ~= nil)
check("and the ride is gone", W.ride == nil) run(1)
check("with its window", r:IsShown(), false)
run(2)

-- it fell through: why, and back to the same place
Win.Toggle(false)
W.ride = { id = "6", state = "requesting", driver = "Cheap Lock", driverKey = cheap.key, dest = "Ratchet", price = 30000, at = G.now() }
Ride.Open()
check("declined", to("declined"), "2 Declined") run(1) picture("rideno", r) fitsSmall("declined")
check("the button looks further", r.action:GetText(), "Find Another")
r.action:Click() run(0.5)
check("in Travel, at the same place, with nobody picked", tostring(Win.IsShown()) .. " " .. tostring(Travel.state.place) .. " " .. tostring(Travel.state.sel), "true Ratchet nil")
check("and the small window is gone", r:IsShown(), false)
Travel.Filter(nil)

-- a Warlock only heard about can be asked: not grey, but told apart, and behind the confirmed one at that price
do
	driver("Aaa Heard", "Ratchet", 3, "open", { told = true })
	local ours, heard
	local rows = Travel.Rows("Ratchet", true, price)
	for i, row in ipairs(rows) do if row.key == cheap.key then ours = i elseif row.told then heard = i end end
	check("heard about: after the confirmed one", ours and heard and ours < heard)
	check("not grey, and says so", tostring(rows[heard].grey) .. " " .. rows[heard].status:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "false Unconfirmed")
	for _, row in ipairs(rows) do if row.key:match("^busy") then check("busy stays grey", row.grey) end end
	Travel.Filter(nil) Win.Show("travel") Travel.Select(rows[heard].key) Win.Refresh() -- (no time passes: the engine drops one nobody vouches for)
	check("the status line warns", f.status:GetText():match("They may be gone") ~= nil and travel.action:IsEnabled()) picture("heard", f)
	W.drivers[W.Key("Aaa Heard")] = nil Travel.state.sel = nil run(0.5)
end

-- a long list scrolls, and gives the scroll bar its room
do
	local wide = travel.list.rows[1]:GetWidth()
	for i = 1, 30 do driver("Extra" .. i .. " Lock", "Ratchet", 20 + i) end
	Travel.Filter(nil) Win.Show("travel") run(1)
	check("a long list makes room for its scroll bar", #travel.list.data > 30 and travel.list.rows[1]:GetWidth() < wide)
	fits("long list", travel)
	for i = 1, 30 do W.drivers[W.Key("Extra" .. i .. " Lock")] = nil end
	run(1)
	check("and takes it back", travel.list.rows[1]:GetWidth(), wide)
	Travel.Filter("Moonglade") run(0.5) Win.Refresh()
	check("nothing there: a way back", travel.list.offer:IsShown() and travel.list.offer:GetText(), "Show All Locations")
	travel.list.offer:Click() run(0.5)
	check("which shows all again", Travel.state.place == nil and #travel.list.data > 0 and not travel.list.offer:IsShown())
end

-- arrival opens the small window, not the big one
Win.Toggle(false)
W.ride = { id = "7", state = "arrived", driver = "Cheap Lock", driverKey = cheap.key, dest = "Ratchet", price = 30000, at = G.now() }
W.Fire("RIDE", W.ride) run(1)
check("arrival opens the small window only", r:IsShown() and not Win.IsShown())
check("with whom to pay", r.say:GetText():match("^You're there%. Open a trade with Cheap Lock.* and pay ") ~= nil)
check("too late to cancel: no button", r.action:IsShown(), false) picture("ridepay", r) fitsSmall("arrived")
W.ride.paidSoFar = 10000 W.Fire("RIDE", W.ride) run(1)
check("less what is paid already", UI.PayTotal(UI.Ride()), 20000)
check("done", to("done", { paidSoFar = false, paid = 30000 }) .. r.action:GetText(), "6 Close")
run(5) check("it stays a moment", r:IsShown()) run(7) check("and closes by itself", r:IsShown(), false)
check("nothing asks for stars", travel.stars == nil and W.Rate == nil and W.Eats.Rate == nil)
W.ride = nil W.Fire("RIDE", nil) run(9)

-- ways in
UI.Show("confirm", cheap.key) check("[Book] in chat: that Warlock picked", Travel.state.sel.key .. " " .. Travel.state.place, cheap.key .. " Ratchet")
W.SlashCommand("winterspring") check("/wardash <place>", names(travel.list.data), "mid")
W.SlashCommand("dear") check("/wardash <name>", names(travel.list.data), "dear")
W.SlashCommand("zzzqqq") check("/wardash <nobody>", travel.list.empty:GetText(), "No place or player called zzzqqq.")
Travel.Filter(nil) Win.Refresh()

-- food
W.Eats.probe = { state = "on" } -- (the stand-in has no items to look up)
if CLASS ~= "MAGE" then
	local mages = { { key = "m1", name = "Dear Mage", fee = 20000, water = 40, sameZone = true, at = 0 }, { key = "m2", name = "Cheap Mage", fee = 5000, water = 20, food = 20, at = 0 } }
	W.Eats.Couriers = function() return mages end
	W.Mod("UI.Food").listed = function() return mages end
	local sent, order
	W.Eats.PlaceOrder = function(key, rows, limit) sent = { key = key, rows = rows, limit = limit } order = { id = "1", state = "waiting", role = "buyer", mageName = "Cheap Mage", fee = 5000, at = G.now(), rows = {} } return "1" end
	W.Eats.MyOrder = function() return order end
	W.Eats.StatusText = function(o) return "order " .. o.state end
	W.Eats.CancelOrder = function() order.state = "cancelled" end
	W.Eats.TradeWarning = function() end
	Win.Show("provisions") run(0.5)
	local p = page()
	check("the cheapest Mage first", names(p.list.data), "m2 m1")
	p.list.rows[2].cells[1]:Click() run(0.5)
	check("a favourite Mage is first", names(p.list.data), "m1 m2")
	p.list.rows[1].cells[1]:Click() run(0.5)
	check("and not after a second click", names(p.list.data), "m2 m1")
	p.list.rows[1]:Click()
	for _ = 1, 5 do p.kinds.water.more:Click() end
	for _ = 1, 3 do p.kinds.food.more:Click() end
	check("six stacks at most", W.Mod("UI.Provisions").state.water .. "+" .. W.Mod("UI.Provisions").state.food, "5+1")
	run(1) picture("basket", f) fits("basket", p) p.order:Click()
	check("the order goes out", sent.key .. " " .. sent.rows[1].stacks .. " " .. sent.rows[2].stacks .. " " .. sent.limit, "m2 5 1 5000")
	order.state = "accepted" run(2)
	check("accepted: the hand-over button", p.got:IsShown()) print("     " .. f.status:GetText())
	p.order:Click() check("cancelled", order.state, "cancelled")
end

-- the player's own services
local DR = W.Drive
Win.Show("services") run(0.5)
local sv = page()
local Services = W.Mod("UI.Services")
if CLASS == "WARLOCK" then
	local p = sv.sell
	check("a Warlock sells", p:IsShown())
	p.price:SetText("10s") p.price:Run("OnEnterPressed") run(0.5)
	check("a price under the shared network's minimum is kept", DR.char().price, 1000) print("     " .. f.status:GetText())
	p.price:SetText("60s") p.price:Run("OnEnterPressed") run(0.5)
	check("under 1g: current Wuber hides you", p.warn:GetText():find("Wuber", 1, true) ~= nil or p.warn:GetText())
	check("a new Warlock starts where everybody sees them", W.CHAR_DEFAULTS.price >= W.WUBER_FLOOR and W.PriceReach(W.CHAR_DEFAULTS.price) == nil)
	p.price:SetText("1g 50s") p.price:Run("OnEnterPressed") run(0.5)
	check("the price is saved", DR.char().price, 15000)
	p.dest:SetText("Ratchet") p.dest:Run("OnEnterPressed") run(0.5)
	check("the place is saved", DR.Dest(), "Ratchet")
	p.open:Choose("Open") run(0.5)
	check("no clickers: not open", DR.IsOpen(), false) print("     " .. f.status:GetText())
	grown = true
	G.event("GROUP_ROSTER_UPDATE") run(2)
	for _ = 1, 2 do
		for _, it in ipairs(p.crew:Open()) do if it.text:match("^Add ") then it.pick() break end end
		run(0.5)
	end
	print("     crew: " .. p.crewText:GetText())
	check("two clickers", #DR.Crew(), 3)
	p.open:Choose("Open") run(1)
	check("open", DR.IsOpen()) print("     " .. f.status:GetText() .. " / " .. tostring(p.warn:GetText()))
	check("listed on the network at that price", W.Char().price, 15000)
	check("the big button is on the screen", DR.button and DR.button:IsShown()) print("     " .. tostring(DR.button.title:GetText()) .. " / " .. tostring(DR.button.sub:GetText()))
	DR.Request("Rider One", "manual", "wtb summon ratchet") run(1)
	fits("riders", p) picture("riders", f) picture("bigbutton", DR.button)
	check("a rider is listed", #p.list.data, 1) print("     " .. p.list.data[1].who .. ", " .. p.list.data[1].status)
	p.list.rows[1]:Click() run(0.5)
	check("and can be removed", p.drop:IsEnabled())
	p.drop:Click() run(1)
	check("removed", next(DR.customers) == nil or #DR.Sorted() == 0)
	DR.Request("Rider Two", "manual", "wtb summon ratchet") DR.Request("Rider Three", "manual", "wtb summon ratchet") run(1)
	for _, c in ipairs(DR.Sorted()) do if c.state == "lead" then DR.Invite(c) end end run(1)
	p.list.rows[2]:Click() run(3)
	check("the second rider stays picked", p.list.selected, p.list.data[2].key)
	local two = DR.customers[p.list.selected]
	print("     " .. two.name .. " " .. two.state .. " owes " .. DR.Due(two))
	check("one in line can't be marked as paid, only removed", p.drop:IsEnabled() and not p.paid:IsEnabled())
	two.state = "arrived" Win.Refresh() run(0.2)
	check("one who arrived can", p.paid:IsEnabled())
	local rides = DR.session.rides
	p.paid:Click() run(0.2)
	local r for _, x in ipairs(p.list.data) do if x.key == two.key then r = x end end
	check("then the row says so, owes nothing and the button is off", (r and r.status .. r.due or "gone") .. tostring(p.paid:IsEnabled()), "Paid0false")
	check("and the ride is counted", DR.session.rides, rides + 1)
	for _, c in ipairs(DR.Sorted()) do DR.Do("DROP", c.name) end run(1)
	run(1)
	GetChannelList = function() return 1, "General - Tanaris", false, 2, "Trade - City", false, 4, "LocalDefense", false, 5, "WarDashRideA", false, 6, "MyGuildies", false, 7, "Trade (Services) - City", false end
	run(2)
	local line = press("WarDashAdvertButton")
	check("a public advert, only from a click", line, "/2 Selling summons to " .. DR.Dest() .. ", " .. W.Money(DR.EffectivePrice()) .. ". Pay after you land. /w me.") print("     " .. f.status:GetText())
	run(0.2) check("and at once another", press("WarDashAdvertButton"):match("^/2 ") ~= nil)
	local function menu() local t = {} for i, m in ipairs(p.where:Open()) do t[i] = (m.on and "+" or "") .. m.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end return table.concat(t, ", ") end
	check("the channels to choose from", menu(), "Yell, Say, General, +Trade, +Services (not here), +LFG (not here), MyGuildies")
	local function tick(name) for _, m in ipairs(p.where:Open()) do if m.text:find(name, 1, true) then m.pick() end end run(0.3) end
	tick("Yell") tick("General")
	local went = {}
	for i = 1, 4 do went[i] = press("WarDashAdvertButton"):match("^/%S+") run(0.1) end
	check("one after the other", table.concat(went, " "), "/y /1 /2 /y")
	check("it says where, and what is next", f.status:GetText() .. " | " .. p.where._default, "Posted in Yell. Next: General. | Next: General")
	tick("Yell") tick("General") tick("Trade") tick("My")
	check("a channel of the player's own", press("WarDashAdvertButton"):match("^/%S+"), "/6")
	GetChannelList = function() return 1, "General - Tanaris", false end run(1.5)
	check("none of them here: nothing is posted", _G.WarDashAdvertButton:IsShown(), false)
	p.advert:Click() check("and it says so", f.status:GetText(), "You're in none of your ticked channels here.")
	check("one that was left can be unticked", menu(), "Yell, Say, General, Trade (not here), +Services (not here), +LFG (not here), +myguildies (not here)")
	tick("myg") tick("Services") tick("LFG") check("nothing ticked", p.where._default, "Pick channels") fits("advert", p)
	tick("Yell")
	W.Char().price = 1000 run(1.5) check("a cheap fare has no tag either", press("WarDashAdvertButton"):match("^/y Selling summons to ") ~= nil) W.Char().price = 15000
	W.db.adPlaces = nil run(1.5)
	p.open:Choose("Paused") run(0.5)
	check("paused", DR.IsPaused())
	check("the menu says so", p.open._default:find("Paused", 1, true) ~= nil) p.open:Choose("Open") run(0.5) check("and open again", DR.IsPaused(), false)
	-- a fight while open: nothing protected is touched, the button is emptied
	G.event("PLAYER_REGEN_DISABLED") G.fight(true) run(1)
	check("the big button holds nothing in a fight", DR.button._attr.macrotext == nil)
	G.fight(false) G.event("PLAYER_REGEN_ENABLED") run(1)
	p.open:Choose("Closed") run(1)
	check("closed", DR.IsOpen(), false)
	run(1) check("the big button is gone", DR.button:IsShown(), false)
	DR.db.log.rides[1] = "1700000000,15000,Rider One,Ratchet,t,15000"
	Win.Show("history") run(1.2)
	check("a summon given is in History", page().list.data[1].who .. " " .. page().list.data[1].place .. " " .. page().list.data[1].earned, "Rider One Ratchet 15000")
elseif CLASS == "MAGE" then
	local p = sv.mage
	check("a Mage delivers", p:IsShown())
	W.Eats.CanDeliver = function() return true end
	p.fee:SetText("25s") p.fee:Run("OnEnterPressed") run(0.5)
	check("the fee is saved", W.Eats.Fee(), 2500)
	p.open:Choose("Open") run(1)
	check("delivering", W.Eats.Delivering()) print("     " .. f.status:GetText())
	local o = { id = "o1", state = "waiting", role = "mage", buyerName = "Hungry Bob", key = "hungry bob", fee = 2500, at = G.now(), rows = { { item = "w", stacks = 2 } }, items = { { item = "w", stacks = 2 } } }
	local did
	W.Eats.Offers = function() return o and { o } or {} end
	W.Eats.Order = function() return o end
	W.Eats.AcceptOrder = function(id) did = "yes " .. id o.state = "accepted" end
	W.Eats.OfferText = function() return "Hungry Bob", "2 stacks of water\n", "25s", "" end
	W.Eats.InviteBlock = function() return nil end
	W.Eats.InviteBuyer = function(id) did = "invite " .. id end
	W.Eats.CancelOrder = function(id, why) did = "cancel " .. id .. " " .. why o = nil end
	Win.Toggle(false) W.Fire("EATS", "offer", "o1") run(1)
	check("an order opens the window here", Win.IsShown() and Win.state.tab, "services")
	fits("orders", p) picture("orders", f)
	check("and is listed", p.list.data[1].who .. ": " .. p.list.data[1].what, "Hungry Bob: 2 stacks of water")
	p.yes:Click() check("accept", did, "yes o1") run(1)
	check("then target", press("WarDashTargetButton"), "/target Hungry Bob")
	p.invite:Click() check("or invite", did, "invite o1")
	W.Fire("EATS", "delivered", "o1")
	check("a delivery is kept for History", W.Deals()[1].kind .. " " .. W.Deals()[1].who .. " " .. W.Deals()[1].paid .. " " .. tostring(W.Deals()[1].gave), "food Hungry Bob 2500 true")
	W.db.deals, W.db.dealTotals = nil, nil
	o.buyerName = "Bad|Name" check("a strange name is never put in a macro", press("WarDashTargetButton") == "") o.buyerName = "Hungry Bob"
	p.no:Click() check("can't deliver", did, "cancel o1 c")
	run(1) p.open:Choose("Closed") run(0.5)
	check("stopped", W.Eats.Delivering(), false)
	sv.gates:Click() run(0.5)
	check("the switch shows portals", sv.portals:IsShown() and not sv.mage:IsShown() and not sv.gates:IsEnabled())
	fits("portals", sv.portals) picture("portals", f)
	-- adverts: food, then portals, through the same channels
	do
		local P, spells = W.Portals, IsPlayerSpell
		GetChannelList = function() return 1, "General - Tanaris", false, 2, "Trade - City", false end
		check("no portal advert before they are offered", _G.WarDashPortalAdvertButton == nil or not _G.WarDashPortalAdvertButton:IsShown())
		IsPlayerSpell = function(id) return id == 10059 or id == 11417 or id == 11416 or id == 11418 end
		local item = C_Item C_Item = { GetItemCount = function() return 3 end }
		sv.portals.open:Choose("Open") run(1)
		check("portals are offered", P.On())
		local line = press("WarDashPortalAdvertButton")
		check("a portal advert", line, "/2 Selling portals to " .. (W.Faction() == "A" and "Stormwind and Ironforge" or "Orgrimmar and Undercity") .. ", " .. W.Money(P.Price()) .. " each. Whisper me.") print("     " .. f.status:GetText())
		W.Messages.Set("portalad", "Ports to {cities} for {price}!") run(0.2)
		check("in the Mage's own words", press("WarDashPortalAdvertButton"):match("^/2 Ports to .+ for .+!$") ~= nil) W.Messages.Set("portalad", nil)
		fits("portals, open", sv.portals) picture("portalsad", f)
		sv.portals.open:Choose("Closed") run(0.5) C_Item, IsPlayerSpell = item, spells
		sv.food:Click() run(0.5) o = nil sv.mage.open:Choose("Open") run(1)
		check("a food advert has no tag", press("WarDashFoodAdvertButton"), "/2 Conjured food & water, up to 6 stacks for 25s. I come to you. Whisper me.")
		picture("foodad", f) sv.mage.open:Choose("Closed") run(0.5)
	end
end

-- where adverts go
if CLASS ~= "WARLOCK" then
	GetChannelList = function() return 1, "General - Tanaris", false, 2, "Trade - City", false, 4, "LocalDefense", false, 6, "MyGuildies", false end
end

-- a Warlock asks this player to click
W.Fire("DRIVE_OFFER", "Big Boss", nil) run(0.5)
check("a crew offer asks first", popups[#popups] and popups[#popups].id, "WARDASH_CREW")

-- settings: every box flips its own setting and back
Win.Show("settings") run(0.5)
for _, c in ipairs(page().options.checks) do
	local was = c.row.get()
	c:SetChecked(not was) c:Run("OnClick") run(0.3)
	local flipped = c.row.get() == not was
	c:SetChecked(was) c:Run("OnClick") run(0.3)
	check("setting: " .. c.row.label, flipped and c.row.get() == was)
end
page().options.realm:Open()[7].pick() run(0.5)
check("the server type", W.RulesetKnown(), "EU-PvP")
do
	local l, _, _, t = G.rect(page())
	local x, _, _, y = G.rect(page().options.realm)
	check("the server type is in the page, not in the title bar", x > l and y < t)
end

-- messages: every line opens, an own text is kept, a bad one refused, the default comes back
page().toMessages:Click() run(0.5)
local ms, Msg = page().messages, W.Mod("UI.Messages")
fits("messages", ms) picture("messages", f)
local seller = DR.IsWarlock()
do
	local heads, under = {}, {}
	for _, r in ipairs(ms.list.data) do
		if r.head then heads[#heads + 1] = r.label under[#heads] = 0 else under[#heads] = under[#heads] + 1 end
	end
	check("three sections on every character", table.concat(heads, ", "), CLASS == "MAGE" and "When you take a summon, When you sell food or portals, When you summon others" or "When you take a summon, When you summon others, When you sell food or portals")
	check("and what is in them", table.concat(under, " "), CLASS == "MAGE" and "2 2 13" or "2 13 2")
	check("opens on a message of this class", Msg.state.kind, ({ WARLOCK = "advert", MAGE = "foodad" })[CLASS] or "thankyou")
	ms.list.rows[2]:Click() run(0.5)
	check("a click picks one", Msg.state.kind, "thankyou")
end
local function open(kind)
	Msg.state.kind = kind run(1.2)
	return ms.edit:GetText()
end
local function type_(t) ms.edit:SetText(t) ms.edit:Run("OnTextChanged", true) run(0.5) end
for _, k in ipairs(Msg.Kinds()) do
	local was = open(k.key)
	check(k.key .. ": words and preview", #was > 5 and not ms.read:GetText():find("[{}]") and ms.read:GetText() ~= "")
	check(k.key .. ": nothing to save yet", ms.save:IsEnabled(), false)
	type_(was .. " Cheers!")
	check(k.key .. ": the preview follows", ms.read:GetText():sub(-7), "Cheers!")
	ms.save:Click() run(0.5)
	check(k.key .. ": saved" .. (ms.save:IsEnabled() and " (" .. f.status:GetText() .. ")" or ""), ms.save:IsEnabled(), false)
	open("cancel") open("thankyou")
	check(k.key .. ": still there", open(k.key), was .. " Cheers!")
	type_("Buy gold at www.example.com") ms.save:Click() run(0.5)
	check(k.key .. ": spam is refused", f.status:GetText():match("^Not saved") ~= nil)
	type_("Hello {nmae}") ms.save:Click() run(0.5)
	check(k.key .. ": a mistyped detail is refused", f.status:GetText(), "Not saved: nothing fills in {nmae}.")
	ms.undo:Click() run(0.5)
	check(k.key .. ": undo", ms.edit:GetText(), was .. " Cheers!")
	if k.auto then
		local on = k.auto.get()
		ms.auto:SetChecked(not on) ms.auto:Run("OnClick") run(0.3)
		check(k.key .. ": its switch", k.auto.get(), not on)
		k.auto.set(on)
	end
	ms.reset:Click() run(0.5)
	check(k.key .. ": the default is back", ms.edit:GetText() == was and not ms.reset:IsEnabled())
end
open("thankyou")
type_("Cheers ") ms.add:Open()[1].pick() run(0.5)
check("a detail from the menu", ms.edit:GetText() .. "|" .. ms.read:GetText(), "Cheers {driver}|Cheers Bea")
ms.edit:Run("OnEnterPressed") run(0.5)
check("Enter saves it where the ride reads it", W.db.thankText, "Cheers {driver}")
ms.reset:Click()
check("a cancel that asks for a summon is refused", W.Messages.Set("cancel", "no summon please"), false)
check("the cancel whisper", (function()
	local was = W.ride
	W.Messages.Set("cancel", "Something came up, sorry {driver}")
	W.ride = { driver = "Cheap Lock", state = "accepted" }
	local t = W.CancelWhisper()
	W.ride = was
	W.Messages.Set("cancel", nil)
	return t
end)(), "Something came up, sorry Cheap")
do
	local plain = DR.ReplyText("Ratchet")
	check("an answer without the request is refused", W.Messages.Set("reply", "Come to {dest}"), false)
	W.Messages.Set("reply", "{dest} summons here, {price}! Whisper me {request}")
	check("the player's own answer goes out", DR.ReplyText("Ratchet"), "Ratchet summons here, " .. W.Money(DR.EffectivePrice()) .. "! Whisper me summon Ratchet")
	W.Messages.Set("reply", nil)
	check("and the built-in one again", DR.ReplyText("Ratchet"), plain)
	open("advert")
	print("     " .. ms.edit:GetText() .. " -> " .. ms.read:GetText())
	local fare = W.Char().price
	W.Char().price = 1000 run(1.2)
	check("a cheap advert has no tag", ms.read:GetText():match("^Selling summons to ") ~= nil)
	W.Char().price = fare
	W.Messages.Set("foodad", "Fresh bread, {price} a stack run")
	check("the Mage's own advert", W.Eats.AdvertText(), "Fresh bread, " .. W.Money(W.Eats.Fee()) .. " a stack run")
	W.Messages.Set("foodad", nil)
	check("gold selling is still refused", W.Messages.Set("portalad", "Selling gold, {price}"), false)
end
page().toOptions:Click() run(0.5)
check("back to the options", page().options:IsShown() and not ms:IsShown())
W.db.rides = { { at = 1700000000, driver = "Cheap Lock", dest = "Ratchet", price = 20000 } }
W.db.totals = nil DR.db.log.rides[1] = "1700000100,15000,Rider One,Ratchet,t,15000" DR.db.stats.rides, DR.db.stats.copper = 1, 15000
W.db.portals = { { at = 1700000200, who = "Gate Mage", dest = "Ironforge", paid = 12000 } } -- (kept by 0.5.0)
W.AddDeal({ at = 1700000300, kind = "food", who = "Hungry Bob", dest = "Tanaris", paid = 2500, gave = true })
W.AddDeal({ at = 1700000400, kind = "portal", who = "No Coin", dest = "Ironforge", gave = true })
Win.Show("history") run(1.2)
do
	local p = page()
	local function seen() local t = {} for i, r in ipairs(p.list.data) do t[i] = r.who:match("^%S+") .. ":" .. (r.spent and "-" .. r.spent or r.earned and "+" .. r.earned or "?") end return table.concat(t, " ") end
	local function status() return (f.status:GetText():gsub("|T.-|t", "")) end
	check("one list, newest first, both sides", seen(), "No:? Hungry:+2500 Gate:-12000 Rider:+15000 Cheap:-20000")
	check("the old portals moved over", W.db.portals == nil and #W.Deals(), 3)
	check("spent and earned", status(), "All time. Spent: 3g 20s (2 bought)   Earned: 1g 75s (3 sold)")
	fits("history", p) picture("trips", f)
	p.side.buttons[2]:Click() run(0.5)
	check("bought", seen() .. " / " .. status(), "Gate:-12000 Cheap:-20000 / All time. Spent: 3g 20s (2 bought)")
	p.side.buttons[3]:Click() run(0.5)
	check("sold", seen() .. " / " .. status(), "No:? Hungry:+2500 Rider:+15000 / All time. Earned: 1g 75s (3 sold)")
	p.kind:Open()[4].pick() run(0.5)
	check("sold food", seen() .. " / " .. status(), "Hungry:+2500 / All time. Earned: 25s (1 sold)")
	p.side.buttons[2]:Click() run(0.5)
	check("food bought: none, and a way back", p.list.offer:IsShown() and p.list.offer:GetText(), "Show Everything") fits("history, nothing", p)
	p.list.offer:Click() run(0.5)
	check("everything again", #p.list.data, 5)
	p.list.heads[5]:Click() run(0.5) check("sorted by what was spent", p.list.data[1].spent ~= nil)
	W.Mod("UI.History").state.sort.key, W.Mod("UI.History").state.sort.desc = "at", true
end

-- [Book] in chat, without a tag
do
	local function link(text, who) local _, t = W.BookChatFilter(nil, "CHAT_MSG_YELL", text, who) return (t:match("|Haddon:wuber:book:(.-)|h")) end
	local name = cheap.name
	check("an open Warlock's line gets the link", link("Selling summons to Ratchet, 2g. /w me.", name), cheap.key)
	check("one with the old tag too", link("[Wuber] Taxi to Ratchet", name), cheap.key)
	check("other talk doesn't", tostring(link("anyone for Stratholme", name)), "nil")
	check("nor somebody who asks", tostring(link("WTB summon to Ratchet", name)) .. tostring(link("summon to Ratchet anyone?", name)), "nilnil")
	check("nor a stranger", tostring(link("Selling summons to Ratchet", "Total Stranger")), "nil")
	local P = W.Portals
	local code, city for _, c in ipairs(P.CITIES) do if not code and P.City(c.code) then code, city = c.code, c end end
	local sellers = P.Sellers()
	sellers["gate mage"] = { name = "Gate Mage", key = "gate mage", offered = { [code] = true }, price = 5000, from = "Gadgetzan", state = "open", queue = 0, at = G.now(), map = 1 }
	check("a portal Mage's line gets it", link("Selling portals to " .. city.place .. ", 50s each.", "Gate Mage"), "portal:gate mage")
	check("but not for summons", tostring(link("Selling summons", "Gate Mage")), "nil")
	Win.Toggle(false)
	check("a click opens Travel on that Mage", W.BookLinkClick("addon:wuber:book:portal:gate mage") and Win.state.tab .. " " .. tostring(Travel.state.sel and Travel.state.sel.key), "travel portal:" .. code .. ":gate mage")
	W.BookLinkClick("addon:wuber:book:" .. cheap.key)
	check("or on that Warlock", Travel.state.sel and Travel.state.sel.key, cheap.key)
	check("and asks nobody", W.ride == nil and P.Mine() == nil)
	sellers["gate mage"] = nil Travel.Filter(nil)
end

Win.Show("travel") Travel.Select(cheap.key) run(0.5) picture("picked", f)
-- a fight: the window opens, closes and asks without a blocked call
Win.Show("travel") Travel.Select(cheap.key) run(1)
G.event("PLAYER_REGEN_DISABLED") G.fight(true) run(1)
Win.Toggle(false) Win.Toggle(true) run(1)
for _, t in ipairs(f.tabs) do t:Click() run(0.5) end
Win.Show("travel") run(1)
if not grown then
	travel.action:Click() run(0.5)
	check("asks in a fight, without a whisper", W.ride and W.ride.state, "requesting")
	check("and the small window opens", Ride.IsShown() and not Win.IsShown())
	run(2) Ride.frame.action:Click() run(1)
	check("cancels in a fight too", W.ride == nil)
	Win.Toggle(true)
end
G.fight(false) G.event("PLAYER_REGEN_ENABLED") run(1)
check("the secure button is back", _G.WarDashRequestButton:IsShown())
_G.WarDashMinimapButton:Click() run(0.5)
check("the minimap button closes it", Win.IsShown(), false)
check("and nothing secure stays on the screen", _G.WarDashRequestButton:IsShown(), false)
if W.lastError then print("lastError: " .. tostring(W.lastError)) end
print(G.failures() == 0 and "all passed" or G.failures() .. " failed")
os.exit(G.failures() == 0 and 0 or 1)
