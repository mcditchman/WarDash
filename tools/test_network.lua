-- Several players, each with an own copy of the whole addon in an own stand-in game (tools/game.lua), who hear each other's addon
-- messages: a fare under the shared network's lowest, a ride at that fare, and a Mage portal from the listing to the arrival.
-- Nothing that only WarDash knows may go out under the shared prefix. With a folder of the real Wuber as second argument one more
-- player runs that: fares from 50 silver reach it, lower ones never do.
-- usage: lua5.1 tools/test_network.lua [addonDir] [wuberDir]
local dir, wuber = arg[1] or ".", arg[2]
local failed, players, order, wire, groups = 0, {}, {}, {}, {}
local function check(what, got, want)
	if want == nil then want = true end
	local ok = got == want
	if not ok then failed = failed + 1 end
	print((ok and "ok   " or "FAIL ") .. what .. (ok and "" or ": got " .. tostring(got) .. ", want " .. tostring(want)))
end

unpack = unpack or table.unpack
local function gone(what, got) check(what, got == nil) end
local real = loadfile
local function player(name, class, from, toc, addon)
	local env = setmetatable({ CLASS = class, ADDON = addon, arg = { from, toc } }, { __index = _G })
	env._G = env
	-- (what the stand-in changes in the game's own tables stays the same for all: string.format, table.maxn)
	env.loadfile = function(path)
		local f, err = real(path)
		if not f then return nil, err end
		if setfenv then setfenv(f, env) else debug.setupvalue(f, 1, env) end
		return f
	end
	local me = { name = name, env = env, chans = { "General - Tanaris", "Trade - City" }, spells = {}, inbox = {}, mail = {}, zone = { "Tanaris", "Gadgetzan", 71 } }
	players[name], order[#order + 1] = me, me
	me.G = env.loadfile(dir .. "/tools/game.lua")()
	me.W = me.G.W
	env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) me.mail[#me.mail + 1] = tostring(t) end }
	env.UIErrorsFrame = { AddMessage = function() end }
	env.StaticPopup_Show = function() end
	env.ERR_TRADE_COMPLETE = "Trade complete."
	local function mates()
		local t = {}
		for _, n in ipairs(groups[name] or {}) do if n ~= name then t[#t + 1] = n end end
		return t
	end
	env.UnitName = function(u)
		if u == "player" then return name end
		if u == "NPC" then return me.trading end
		local i = tostring(u):match("^party(%d)$")
		return i and mates()[tonumber(i)] or nil
	end
	env.UnitFullName = function(u) return env.UnitName(u), "Realm" end
	env.UnitExists = function(u) return env.UnitName(u) ~= nil end
	env.UnitInParty = function(u) return u ~= "player" and env.UnitExists(u) end
	env.UnitIsGroupLeader = function(u) return groups[name] ~= nil and groups[name][1] == env.UnitName(u) end
	env.IsInGroup = function() return groups[name] ~= nil end
	env.GetNumGroupMembers = function() return groups[name] and #groups[name] or 0 end
	env.GetNumSubgroupMembers = function() return #mates() end
	env.IsPlayerSpell = function(id) return class == "WARLOCK" or me.spells[id] == true end
	env.IsSpellKnown = env.IsPlayerSpell
	env.C_Spell = { GetSpellName = function(id) return "Portal: " .. id end }
	env.C_Item = { GetItemCount = function(id) return id == 17032 and (me.runes or 0) or 0 end }
	env.GetZoneText = function() return me.zone[1] end
	env.GetRealZoneText, env.GetSubZoneText, env.GetMinimapZoneText = env.GetZoneText, function() return me.zone[2] end, function() return me.zone[2] end
	env.C_Map = { GetBestMapForUnit = function() return me.zone[3] end, GetMapInfo = function() return nil end }
	env.GetPlayerTradeMoney, env.GetTargetTradeMoney = function() return me.puts or 0 end, function() return me.gets or 0 end

	-- the chat channels
	env.GetChannelName = function(n)
		for i, c in ipairs(me.chans) do if n == i or tostring(n):lower() == c:lower() then return i, c, 0 end end
		return 0
	end
	env.GetChannelList = function()
		local t = {}
		for i, c in ipairs(me.chans) do t[#t + 1] = i t[#t + 1] = c t[#t + 1] = false end
		return unpack(t, 1, #t)
	end
	env.JoinTemporaryChannel = function(c)
		if me.refuse and c:find(me.refuse) then return me.G.event("CHAT_MSG_CHANNEL_NOTICE", "WRONG_PASSWORD", "", "", c, "", "", 0, 0, c) end
		if env.GetChannelName(c) == 0 then
			me.chans[#me.chans + 1] = c
			env.C_Timer.After(0.3, function() me.G.event("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", #me.chans .. ". " .. c, "", "", 0, #me.chans, c) end)
		end
		return 1, c
	end
	env.LeaveChannelByName = function(c) for i, n in ipairs(me.chans) do if n:lower() == tostring(c):lower() then table.remove(me.chans, i) break end end end

	-- addon messages
	env.C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, IsAddonMessagePrefixRegistered = function() return true end }
	env.C_ChatInfo.SendAddonMessage = function(prefix, text, how, to)
		assert(#text <= 255, "message too long")
		local chan = how == "CHANNEL" and me.chans[tonumber(to)] or nil
		if how == "CHANNEL" and not chan then return 7 end
		wire[#wire + 1] = { from = name, prefix = prefix, text = text, how = how, to = to, chan = chan }
		for _, p in ipairs(order) do
			local hears = how == "WHISPER" and p.name:lower() == tostring(to):lower():gsub("%-realm$", "")
			if chan and p ~= me then for _, c in ipairs(p.chans) do hears = hears or c == chan end end
			if hears then p.inbox[#p.inbox + 1] = { prefix, text, how, name, p.name, 0, chan and 5 or 0, chan or "" } end
		end
		return 0
	end

	-- the group
	env.C_PartyInfo = {
		InviteUnit = function(who)
			local p = players[tostring(who):gsub("%-Realm$", "")]
			if p and not groups[p.name] then p.invitedBy = name p.G.event("PARTY_INVITE_REQUEST", name) end
		end,
		LeaveParty = function() me.leave() end,
	}
	env.AcceptGroup = function()
		local by = me.invitedBy
		if not by then return end
		groups[by] = groups[by] or { by }
		table.insert(groups[by], name)
		groups[name], me.invitedBy = groups[by], nil
		for _, n in ipairs(groups[by]) do if players[n] then players[n].G.event("GROUP_ROSTER_UPDATE") end end
	end
	me.leave = function()
		local g = groups[name]
		if not g then return end
		for i, n in ipairs(g) do if n == name then table.remove(g, i) break end end
		groups[name] = nil
		if #g == 1 then groups[g[1]] = nil end
		for _, n in ipairs({ name, unpack(g) }) do if players[n] then players[n].G.event("GROUP_ROSTER_UPDATE") end end
	end
	me.G.event("ADDON_LOADED", addon or "WarDash") me.G.event("PLAYER_LOGIN") me.G.event("PLAYER_ENTERING_WORLD", true, false)
	return me
end
local function run(seconds)
	for _ = 1, seconds * 5 do
		for _, p in ipairs(order) do
			local mail = p.inbox
			p.inbox = {}
			for _, m in ipairs(mail) do p.G.event("CHAT_MSG_ADDON", unpack(m, 1, 8)) end
			p.G.run(0.2, 0.2)
		end
	end
end
local function trade(from, to, copper)
	from.trading, to.trading, from.puts, to.gets = to.name, from.name, copper, copper
	for _, p in ipairs({ from, to }) do p.G.event("TRADE_SHOW") p.G.event("TRADE_MONEY_CHANGED") p.G.event("PLAYER_TRADE_MONEY") p.G.event("TRADE_ACCEPT_UPDATE", 1, 1) end
	for _, p in ipairs({ from, to }) do p.G.event("TRADE_CLOSED") p.G.event("UI_INFO_MESSAGE", 1, "Trade complete.") end
	from.trading, to.trading, from.puts, to.gets = nil, nil, nil, nil
end
local function press(p, name)
	local b = p.env[name]
	if not (b and b:IsShown()) then return "not there" end
	b:Run("PreClick", "LeftButton", false)
	local macro = b._attr.macrotext
	b:Run("PostClick", "LeftButton", false)
	return macro
end
local function said(p, what) for _, t in ipairs(p.mail) do if t:find(what, 1, true) then return true end end return false end
-- the messages of one kind under a prefix
local function sent(prefix, kind, from, how)
	local n = 0
	for _, m in ipairs(wire) do
		if m.prefix == prefix and m.text:match("^(%w+)~") == kind and (not from or m.from == from) and (not how or m.how == how) then n = n + 1 end
	end
	return n
end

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
-- up to 60 silver: both networks
sell.price:SetText("60s") sell.price:Run("OnEnterPressed") run(70)
check("Rita sees 60 silver", rita.W.drivers.lorn and rita.W.drivers.lorn.price, 6000)
check("the shared network has it too", sent("WUBER", "D", "Lorn") > 0)
if wendy then check("Wendy (Wuber) sees 60 silver", wendy.W.drivers.lorn and wendy.W.drivers.lorn.price, 6000) end
if wendy then
	wendy.W.RequestRide("lorn") run(5)
	check("Wendy (Wuber) asks at 60 silver", #DR.Sorted() >= 1 and DR.Sorted()[#DR.Sorted()].price, 6000)
	check("over the shared network", sent("WUBER", "R", "Wendy") >= 1 and sent("WARDASH", "A", "Lorn"), sent("WARDASH", "A", "Lorn"))
	for _ = 1, 3 do if wendy.W.ride and wendy.W.ride.state == "requesting" then press(lorn, "WarDashDriveButton") run(4) end end
	check("and is accepted at 60 silver", wendy.W.ride and wendy.W.ride.acceptedAt ~= nil and wendy.W.ride.price, 6000)
	wendy.W.CancelRide() run(3) wendy.leave() run(3)
end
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
print(failed == 0 and "all passed" or failed .. " failed")
os.exit(failed == 0 and 0 or 1)
