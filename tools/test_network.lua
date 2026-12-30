-- Several players, each with an own copy of the whole addon in an own stand-in game (tools/game.lua), who hear each other's addon
-- messages: a fare under the shared network's lowest, a ride at that fare, and a Mage portal from the listing to the arrival.
-- Nothing that only WarDash knows may go out under the shared prefix. With a folder of the real Wuber as second argument one more
-- player runs that: fares from 50 silver reach it, lower ones never do.
-- usage: lua5.1 tools/test_network.lua [addonDir] [wuberDir]
local dir, wuber = arg[1] or ".", arg[2]
local T = assert(loadfile(dir .. "/tools/players.lua"))(dir)
local check, gone, player, run, trade, press, sent, order, wire, groups = T.check, T.gone, T.player, T.run, T.trade, T.press, T.sent, T.order, T.wire, T.groups

local rita = player("Rita", "WARRIOR", dir, "WarDash.toc")
local lorn = player("Lorn", "WARLOCK", dir, "WarDash.toc")
local mira = player("Mira", "MAGE", dir, "WarDash.toc")
local wendy = wuber and player("Wendy", "WARRIOR", wuber, "Wuber.toc", "Wuber") or nil
for _, p in ipairs(order) do p.W.SetRuleset("EU-PvP") end
check("no channel is held before the window is opened", #rita.chans, 2)
for _, p in ipairs(order) do p.W.SlashCommand("") end
run(45)
local everybody = { rita, lorn, mira }
for _, p in ipairs(everybody) do
	check(p.name .. " is on both networks", p.W.OnNetwork() and p.W.Mod("Net.Own").Online())
	check("  the own channel is never /1 or /2", p.env.GetChannelName("WarDashRideA") > 2)
end
if wendy then check("Wendy (Wuber) is on the shared one", wendy.W.OnNetwork()) end

---------------------------------------------------------------------------
-- A Warlock at 10 silver
---------------------------------------------------------------------------
local DR = lorn.W.Drive
groups.Lorn = { "Lorn", "Clicker", "Helper" }
lorn.G.event("GROUP_ROSTER_UPDATE") run(2)
lorn.zone = { "The Barrens", "Ratchet", 1413 } lorn.W.Mod("UI.Window").Show("services") run(1)
local function pageOf(p) local f = p.W.Mod("UI.Window").frame for i in ipairs(f.tabs) do if f.pages[i]:IsShown() then return f.pages[i], f end end end
local sell = pageOf(lorn).sell
sell.price:SetText("10s") sell.price:Run("OnEnterPressed")
run(1)
for _ = 1, 2 do for _, it in ipairs(sell.crew:Open()) do if it.text:match("^Add ") then it.pick() break end end run(1) end
sell.open:Choose("Open") run(20)
check("Lorn is open", DR.IsOpen()) print("     " .. tostring(sell.warn:GetText()))
local row = rita.W.drivers.lorn
check("Rita sees 10 silver", row and row.price, 1000)
check("nothing of it on the shared network", sent("WUBER", "D", "Lorn"), 0)
if wendy then gone("Wendy (Wuber) does not see Lorn", wendy.W.drivers.lorn) end

-- a ride at that fare
local Travel = rita.W.Mod("UI.Travel")
rita.W.SlashCommand("ratchet") run(1)
check("the row is picked", Travel.state.sel and Travel.state.sel.key, "lorn")
print("     macro: " .. tostring(press(rita, "WarDashRequestButton"))) run(5)
check("Lorn has the request", #DR.Sorted(), 1)
local c = DR.Sorted()[1]
check("at 10 silver", c and c.price, 1000)
check("the request went under WarDash's prefix", sent("WARDASH", "R", "Rita", "WHISPER") >= 1 and sent("WUBER", "R", "Rita") == 0)
for _ = 1, 3 do if rita.W.ride and rita.W.ride.state == "requesting" then press(lorn, "WarDashDriveButton") run(4) end end
check("Lorn accepted", rita.W.ride and rita.W.ride.state ~= "requesting" and rita.W.ride.acceptedAt ~= nil)
check("Rita owes 10 silver, not 50", rita.W.ride and rita.W.ride.price, 1000)
print("     ride: " .. tostring(rita.W.ride and rita.W.ride.state) .. " / " .. tostring(Travel.RideText(rita.W.UI.Ride())))
rita.W.CancelRide() run(5)
rita.leave() run(2)

check("no ride at a low fare under the shared prefix", sent("WUBER", "R") + sent("WUBER", "A"), 0)
-- 60 silver: Wuber shows it up to 2.9.31, from 3.0.1 on it hides fares under 1g
sell.price:SetText("60s") sell.price:Run("OnEnterPressed") run(70)
if wendy then check("Wendy (Wuber) at 60 silver, by her version's lowest fare", wendy.W.drivers.lorn ~= nil, wendy.W.MIN_PRICE <= 6000) end
-- up to 1g 20s: both networks
sell.price:SetText("1g 20s") sell.price:Run("OnEnterPressed") run(70)
-- (the shared network has several channel names: a change made during a shift reaches a rider on another one within minutes)
for _ = 1, 40 do if not wendy or wendy.W.drivers.lorn and wendy.W.drivers.lorn.price == 12000 then break end run(5) end
check("Rita sees 1g 20s", rita.W.drivers.lorn and rita.W.drivers.lorn.price, 12000)
check("the shared network has it too", sent("WUBER", "D", "Lorn") > 0)
if wendy then check("Wendy (Wuber) sees 1g 20s", wendy.W.drivers.lorn and wendy.W.drivers.lorn.price, 12000) end
if wendy then
	wendy.W.RequestRide("lorn") run(5)
	check("Wendy (Wuber) asks at 1g 20s", #DR.Sorted() >= 1 and DR.Sorted()[#DR.Sorted()].price, 12000)
	check("over the shared network", sent("WUBER", "R", "Wendy") >= 1 and sent("WARDASH", "A", "Lorn"), sent("WARDASH", "A", "Lorn"))
	for _ = 1, 3 do if wendy.W.ride and wendy.W.ride.state == "requesting" then press(lorn, "WarDashDriveButton") run(4) end end
	check("and is accepted at 1g 20s", wendy.W.ride and wendy.W.ride.acceptedAt ~= nil and wendy.W.ride.price, 12000)
	wendy.W.CancelRide() run(3) wendy.leave() run(3)
end
-- (Rita's window was closed for the wait: her addon has left the own channel, and is back as soon as she looks)
rita.W.Mod("UI.Window").Show("travel") run(15)
check("Rita is back on WarDash's network", rita.W.Mod("Net.Own").Online())
-- and down again: Wuber hears that Lorn closed, Rita keeps the row
sell.price:SetText("20s") sell.price:Run("OnEnterPressed") run(20)
check("Rita sees 20 silver", rita.W.drivers.lorn and rita.W.drivers.lorn.price, 2000)
if wendy then gone("for Wendy (Wuber) Lorn is gone", wendy.W.drivers.lorn) end
sell.open:Choose("Closed") run(15)
gone("closed: gone for Rita too", rita.W.drivers.lorn)

---------------------------------------------------------------------------
-- A Mage portal
---------------------------------------------------------------------------
mira.spells[10059], mira.spells[11416], mira.runes = true, true, 3
mira.W.Mod("UI.Window").Show("services") run(1)
pageOf(mira).gates:Click() run(1)
local p = pageOf(mira).portals
check("the Portals page", p:IsShown())
p.price:SetText("1g 20s") p.price:Run("OnEnterPressed") run(1)
check("only what she learned can be ticked", tostring(p.cities[1]._enabled) .. tostring(p.cities[2]._enabled) .. tostring(p.cities[3]._enabled), "truetruefalse")
p.open:Choose("Open") run(12)
local f = select(2, pageOf(mira))
check("listed", mira.W.Portals.On()) print("     " .. f.status:GetText())
rita.W.Mod("UI.Window").Show("travel") Travel.Filter(nil) run(1)
local rows = Travel.Rows(nil, false, { key = "price" })
check("Rita sees two portals", #rows, 2) print("     " .. rows[1].place .. " " .. rows[1].price .. " " .. rows[1].kind .. " " .. rows[1].status)
rita.W.SlashCommand("stormwind") run(1)
check("the one to Stormwind is picked", Travel.state.sel and Travel.state.sel.dest, "Stormwind")
local tf = select(2, pageOf(rita))
check("the button says so", pageOf(rita).action:GetText(), "Request Portal") print("     " .. tf.status:GetText())
local Small = rita.W.Mod("UI.Ride")
local function step() local v = Small.View() return (Small.IsShown() and "" or "hidden ") .. v.cur .. " " .. Small.frame.steps[math.min(v.cur, 5)].text:GetText():gsub("|T.-|t", "") end
check("a click types no whisper for it", press(rita, "WarDashRequestButton"), "")
check("the small window follows the portal", step(), "2 Waiting for an answer") run(4)
check("Mira has the order", #mira.W.Portals.Orders(), 1) print("     Rita: " .. tf.status:GetText() .. "\n     Mira: " .. f.status:GetText())
p.yes:Click() run(4)
check("step: meet and pay", step():match("^4 Meet in .* and pay ") ~= nil) print("     " .. step())
check("accepted, invited, joined", mira.W.InGroupWith("rita")) print("     Rita: " .. tf.status:GetText() .. "\n     Mira: " .. f.status:GetText())
trade(rita, mira, 7000) run(3)
gone("part of the price is not all of it", mira.W.Portals.Orders()[1].full) print("     Rita: " .. tf.status:GetText())
trade(rita, mira, 5000) run(3)
check("step: paid", step(), "5 Stay beside the Mage")
check("paid", mira.W.Portals.Orders()[1].full) print("     Rita: " .. tf.status:GetText() .. "\n     Mira: " .. f.status:GetText())
check("the button casts Stormwind", press(mira, "WarDashPortalButton"), "/cast Portal: 10059")
mira.G.event("UNIT_SPELLCAST_SUCCEEDED", "player", "x", 10059) run(3)
print("     Rita: " .. tf.status:GetText())
check("Rita hears that it is open", rita.W.Portals.Mine().openAt ~= nil)
check("step: click it", step(), "5 Click the portal now")
rita.zone = { "Stormwind City", "Trade District", 84 } rita.G.event("ZONE_CHANGED_NEW_AREA") run(4)
check("arrived", rita.W.Portals.Mine() and rita.W.Portals.Mine().state, "done")
check("step: all done", step():match("^6 ") ~= nil and Small.frame.action:GetText(), "Close")
run(8)
gone("Rita left the group", groups.Rita)
check("Mira's list is empty", #mira.W.Portals.Orders(), 0)
check("in both Histories", (rita.W.Deals()[1].paid or 0) .. " " .. (mira.W.Deals()[1].paid or 0) .. " " .. tostring(mira.W.Deals()[1].gave), "12000 12000 true")

-- no, no answer, cancelled, out of runes
rita.zone = { "Tanaris", "Gadgetzan", 71 } run(35)
local P = rita.W.Portals
local function ask() Travel.Select("portal:i:mira") local m, why = P.Request("mira", "i") if m then m.row = Travel.state.sel end run(3) return m, why end
ask() mira.W.Portals.Remove(mira.W.Portals.Orders()[1].id) run(3)
check("declined", P.Mine().state, "declined") print("     Rita: " .. tf.status:GetText())
ask() P.Cancel() run(3)
check("cancelled: gone for Mira", #mira.W.Portals.Orders(), 0)
ask() run(65)
check("no answer", P.Mine() == nil or P.Mine().state, P.Mine() and "timeout" or true)
mira.W.Portals.SetPrice(20000) rita.W.Portals.Sellers().mira.price = 12000 ask()
check("a price she was shown a moment ago counts", #mira.W.Portals.Orders(), 1)
P.Cancel() run(3)
mira.runes = 0 run(15)
check("no runes: paused", rita.W.Portals.Sellers().mira.state, "paused")
check("and nothing to ask", select(2, ask()), "paused")
mira.runes = 1 run(15)
ask() mira.W.Portals.SetOn(false) run(5)
check("Mira stops: Rita is told", P.Mine().state ~= "asking" and P.Mine().state ~= "accepted")
gone("and the row is gone", rita.W.Portals.Sellers().mira)

-- a stranger's messages move nothing
local function fake(prefix, text, how, from, chan) rita.G.event("CHAT_MSG_ADDON", prefix, text, how, from, "Rita", 0, chan and 5 or 0, chan or "") end
fake("WARDASH", "PA~1~zzz~1", "WHISPER", "Mallory") fake("WARDASH", "PS~1~~open", "WHISPER", "Mallory") fake("WARDASH", "PL~1", "CHANNEL", "Mallory", "WarDashRideA")
fake("WARDASH", "PL~1~A~EU-PvP~Nowhere~0~0~0~sss~-5~o~1", "CHANNEL", "Mallory", "WarDashRideA") fake("WARDASH", "", "WHISPER", "Mallory") fake("WARDASH", "D~1~x", "CHANNEL", "Mallory", "WarDashRideA")
gone("a stranger lists nothing", rita.W.Portals.Sellers().mallory)
check("a listing under another channel's name is not read", (fake("WARDASH", "PL~1~A~EU-PvP~Gadgetzan~71~0~0~s~5000~o~0", "CHANNEL", "Mallory", "Trade") or rita.W.Portals.Sellers().mallory) == nil)

---------------------------------------------------------------------------
-- What went over the wire
---------------------------------------------------------------------------
local low, strange, wrong = 0, 0, 0
for _, m in ipairs(wire) do
	local kind = m.text:match("^(%w+)~")
	if m.prefix == "WUBER" and m.from ~= "Wendy" then
		if kind and kind:match("^P[LXRANCS]$") then strange = strange + 1 end
		if kind == "D" then
			local field = {}
			for v in (m.text .. "~"):gmatch("(.-)~") do field[#field + 1] = v end
			if (tonumber(field[7]) or 0) < 5000 then low = low + 1 print("     " .. m.text) end
		end
		if m.chan and m.chan:lower():find("^wardash") then wrong = wrong + 1 end
	elseif m.prefix == "WARDASH" and m.chan and not m.chan:lower():find("^wardash") then wrong = wrong + 1 end
end
check("no low fare under the shared prefix", low, 0)
check("no portal under the shared prefix", strange, 0)
check("each prefix stays in its own channels", wrong, 0)

-- a channel name somebody locked: the next one is used
local gus = player("Gus", "WARRIOR", dir, "WarDash.toc")
gus.refuse = "^WarDashRideA$" gus.W.SlashCommand("") run(80)
check("a locked name gives way to the next", gus.W.Mod("Net.Own").Online() and gus.env.GetChannelName("WarDashRideBA") > 2)

-- adverts without a tag: nobody's addon takes one for a player who wants a summon
do
	local lines = { "Selling summons to Ratchet, 60s. Pay after you land. /w me.", "Selling summons to Gadgetzan, 10s. Pay after you land. /w me.", lorn.W.AdvertText("Blackrock Mountain", 10000),
		"Conjured food & water, up to 6 stacks for 15s. I come to you. Whisper me.", "Selling portals to Orgrimmar, Undercity and Thunder Bluff, 50s each. Whisper me.",
		"Selling portals to Stormwind, 50s each. Whisper me.", "Selling portals to Ironforge and Darnassus, 1g each. Whisper me." }
	for _, p in ipairs({ wendy or lorn, lorn }) do
		local DR, bad = p.W.Drive, {}
		for _, l in ipairs(lines) do
			local what = DR.Careful(l, "public", "Somebody")
			if DR.PublicWant(l) or DR.PortalAsk(l) or what == "invite" or what == "lead" then bad[#bad + 1] = tostring(what) .. ": " .. l end
		end
		check(p.name .. ": no advert reads as a request", table.concat(bad, "; "), "")
		check(p.name .. ": a request still does", DR.Careful("WTB summon to " .. DR.Dest(), "public", "Somebody") ~= "ignore" or DR.PublicWant("WTB summon to Ratchet") ~= nil)
	end
end

for _, q in ipairs(order) do
	if q ~= wendy then
		check(q.name .. ": no error", q.G.failures(), 0)
		if q.W.lastError then print("     lastError: " .. tostring(q.W.lastError)) end
	end
end
print(T.failed() == 0 and "all passed" or T.failed() .. " failed")
os.exit(T.failed() == 0 and 0 or 1)
