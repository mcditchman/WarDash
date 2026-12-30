-- Module: UI.Travel
-- Purpose: The Travel tab: every Warlock's summon and every Mage's portal in a table, filtered by place, cheapest first, and Request.
--   The trip itself is followed in the small window (UI.Ride). It only draws and calls the engine (W.RequestRide, W.Portals, UI.Secure's checks and macros).
-- API: Mod.Rows, Mod.Places, Mod.StatusText, Mod.RideText, Mod.PortalText, Mod.HitchText, Mod.Select, Mod.ShowDriver, Mod.ShowMage, Mod.ShowPlace, Mod.Search, Mod.state
-- From: UI/Classic.lua, written for Wyft's classic view
--
local _, W = ...
local Mod = W.Module("UI.Travel", { "UI.Kit", "UI.Secure", "UI.List", "UI.Window" })
local KitMod, SecureMod, List, Win = W.Mod("UI.Kit"), W.Mod("UI.Secure"), W.Mod("UI.List"), W.Mod("UI.Window")
local UI, P, H, Own = W.UI, W.Portals, W.Hitch, W.Mod("Net.Own")
local call, now, money, note = KitMod.call, KitMod.now, KitMod.money, Win.note
local ACTION_HOLD = 1 -- s after a click in which the button does nothing: Request turns into Cancel under a double-click
local DASH = "-"

local st = {
	place = nil,  -- the filter: a place or a zone
	words = nil,  -- or words that name no place (/wardash <words>)
	sort = { key = "price", desc = false },
	sel = nil,    -- the picked row: { key, price, dest, portal, hitch } (the price and place the player agreed to; portal: { mage's key, city's code };
	              -- hitch: { key, service, code } of a seller from Hitchhiker, W.Hitch)
}
Mod.state = st

local function samePlace(a, b) return a == b or call(W.SamePlace, a, b) == true end

---------------------------------------------------------------------------
-- What the table shows
---------------------------------------------------------------------------

function Mod.StatusText(v)
	local n = v.queue or 0
	if v.state == "open" then return n > 0 and W.Lf("Open (%d waiting)", n) or W.L["Open"] end
	if v.state == "busy" then return n > 0 and W.Lf("Busy (%d waiting)", n) or W.L["Busy"] end
	return W.L["Paused"]
end

-- Every Warlock the player may see (hidden ones and other rulesets are already out: W.DriversSorted). all: busy and paused too.
local STATE = { open = 1, busy = 2, paused = 3 }
local function allRows(all)
	local out = {}
	for _, d in ipairs(W.DriversSorted()) do
		local v = UI.Driver(d.key)
		if v and (all or v.state == "open") then
			local told = d.told == true
			out[#out + 1] = {
				key = v.key, who = v.who, dest = v.dest, place = W.PlaceLabel(v.dest), price = SecureMod.cardFare(v),
				-- (those only heard about come after the confirmed ones at the same price)
				order = (STATE[v.state] or 3) * 100 + (v.queue or 0) + (told and 50 or 0), summons = v.rank, avg = v.avgSummon,
				told = told, grey = v.state ~= "open", tie = W.TieRank(v.key), view = v, fav = call(W.IsFav, v.key) == true,
				kind = W.L["Summon"], status = told and v.state == "open" and "|cffc8b88a" .. W.L["Unconfirmed"] .. "|r" or Mod.StatusText(v),
			}
		end
	end
	for mage, s in pairs(P.Sellers()) do
		for code in pairs(s.offered) do
			local _, city = P.Offer(mage, code)
			if city and (all or s.state == "open") then
				local from = W.PlaceLabel(s.from)
				out[#out + 1] = {
					key = "portal:" .. code .. ":" .. mage, portal = { mage, code }, who = W.ShowName(s.name, "mage", "as"), dest = city.place,
					place = W.PlaceLabel(city.place), price = s.price, order = STATE[s.state] * 100 + s.queue, from = from, queue = s.queue,
					fav = KitMod.favMage(mage), grey = s.state ~= "open" or not P.Near(s), tie = W.TieRank(mage), view = { service = "portal", name = s.name },
					kind = W.L["Portal"], status = s.state == "open" and W.Lf("In %s", from) or W.L["Paused"],
				}
			end
		end
	end
	for _, o in ipairs(H.Rows()) do
		if all or o.state == "open" then
			local s, portal = o.seller, o.service == "portal"
			out[#out + 1] = {
				key = "hitch:" .. o.service .. ":" .. (o.code or "-") .. ":" .. o.key, hitch = { o.key, o.service, o.code }, who = W.ShowName(s.name, portal and "mage" or "driver", "as"),
				dest = o.place, place = W.PlaceLabel(o.place), price = o.price, order = STATE[o.state] * 100 + s.ahead + (not portal and s.helpers < 2 and 50 or 0),
				from = s.place and W.PlaceLabel(s.place) or "?", queue = s.ahead, seller = s, fav = KitMod.favMage(o.key), grey = o.state ~= "open" or o.far == true,
				tie = W.TieRank(o.key), view = { service = o.service, name = s.name, state = o.state, queue = s.ahead }, kind = portal and W.L["Portal"] or W.L["Summon"],
				status = o.state ~= "open" and W.L["Busy"] or portal and (o.far and W.L["Far away"] or W.L["Comes to you"])
					or s.helpers < 2 and W.Lf("%d of 2 clickers", s.helpers) or Mod.StatusText({ state = "open", queue = s.ahead }),
			}
		end
	end
	return out
end

function Mod.ToggleFav(r)
	if r.hitch then KitMod.toggleMage(r.hitch[1]) elseif r.portal then KitMod.toggleMage(r.portal[1]) else call(W.ToggleFav, r.key) end
end

local function matches(r, place, words)
	if place then return samePlace(r.dest, place) or call(W.InZone, r.dest, place) == true end
	local t = words:lower()
	return (r.dest .. "\n" .. r.view.service .. "\n" .. r.view.name):lower():find(t, 1, true) ~= nil
end

-- Mod.Rows(place, all, sort, words). place nil: everywhere; a zone: every place in it. words: a place, a service or a name.
function Mod.Rows(place, all, sort, words)
	local rows = allRows(all)
	if place or words then
		local kept = {}
		for _, r in ipairs(rows) do if matches(r, place, words) then kept[#kept + 1] = r end end
		rows = kept
	end
	return List.Sort(rows, sort or st.sort)
end

-- Mod.Places(all) -> the location filter's choices, by name: { dest, label, n, price (the lowest you can ask for), open (false: all busy) }
function Mod.Places(all)
	local out = {}
	for _, r in ipairs(allRows(all)) do
		local p
		for _, o in ipairs(out) do if samePlace(o.dest, r.dest) then p = o break end end
		if p then
			p.n = p.n + 1
			if p.open == not r.grey then p.price = math.min(p.price, r.price) elseif not r.grey then p.price, p.open = r.price, true end
		else
			out[#out + 1] = { dest = r.dest, label = r.place, n = 1, price = r.price, open = not r.grey }
		end
	end
	table.sort(out, function(a, b) return a.label < b.label end)
	return out
end

-- The status line of the player's own portal (nil: none).
local PORTAL_NO = W.LWords(function() return {
	runes = W.L["%s has no runes left. Pick another Mage."], price = W.L["%s's price went up. Look again."], closed = W.L["%s stopped offering portals. Pick another Mage."],
} end)
function Mod.PortalText()
	local m = P.Mine()
	if not m then return nil end
	local who, place = W.ShowName(m.name, "mage", "as"), W.PlaceLabel(m.city.place)
	if m.state == "asking" then return W.Lf("Asking %s for a portal to %s...", who, place) end
	if m.state == "accepted" then
		if m.openAt then return W.Lf("The portal to %s is open. Click it now, it closes after a minute.", place) end
		if not W.InGroupWith(m.key) then return W.Lf("%s accepted. Join their group and meet them in %s.", who, W.PlaceLabel(m.from)) end
		if not m.full then return W.Lf("Meet %s in %s, open a trade and pay %s.", who, W.PlaceLabel(m.from), money(m.price - m.paid)) end
		return W.Lf("Paid. Stay beside %s, the portal is next.", who)
	end
	if m.state == "done" then return W.Lf("You're in %s.", place) end
	if m.state == "timeout" then return W.Lf("%s didn't answer. Pick another Mage.", who) end
	if m.state == "cancelled" then return W.L["The portal was cancelled."] end
	if m.state == "closed" then return PORTAL_NO.closed:format(who) end
	return PORTAL_NO[m.why or ""] and PORTAL_NO[m.why]:format(who) or W.Lf("%s can't open one right now. Pick another Mage.", who)
end

-- The status line of the player's own trip with a seller from Hitchhiker (nil: none).
local function minutes(m)
	return m.eta and math.max(1, math.ceil((m.eta - (now() - m.etaAt)) / 60)) or nil
end
Mod.minutes = minutes
function Mod.HitchText()
	local m = H.Mine()
	if not m then return nil end
	local who, place, due = W.ShowName(m.name, m.service == "summon" and "driver" or "mage", "as"), W.PlaceLabel(m.place), math.max(0, m.price - m.paid)
	if m.state == "asking" then return W.Lf("Asking %s. They have about a minute to answer.", who) end
	if m.state == "accepted" then
		if m.landed then return W.Lf("You're there. Open a trade with %s and pay %s.", who, money(due)) end
		if (m.ahead or 0) > 0 then return W.Lf("%s accepted. You are number %d in line.", who, m.ahead + 1) end
		if m.service == "summon" then
			if m.box then return W.Lf("Accept the summon to %s now.", place) end
			if not W.InGroupWith(m.key) then return W.Lf("%s accepted. Stay where you are and wait for the group invite.", who) end
			return (m.castAt or m.openAt) and W.Lf("%s is summoning you to %s.", who, place) or W.Lf("In %s's group. Your summon to %s is next.", who, place)
		end
		if m.openAt then return W.Lf("The portal to %s is open. Click it now, it closes after a minute.", place) end
		if m.service == "portal" and not W.InGroupWith(m.key) then return W.Lf("%s accepted and comes to you. Accept their group invite.", who) end
		if m.full then return W.Lf("Paid. Stay beside %s, the portal is next.", who) end
		if m.here then return W.Lf("%s is here. Open a trade and pay %s.", who, money(due)) end
		local min = minutes(m)
		return min and W.Lf("%s is on the way to you, about %d min.", who, min) or W.Lf("%s is on the way to you. Stay where you are.", who)
	end
	if m.state == "done" then return m.service == "food" and W.L["Your food and water are here."] or W.Lf("You're in %s.", place) end
	if m.state == "timeout" then return W.Lf("%s didn't answer. Pick somebody else.", who) end
	if m.state == "cancelled" then return W.L["You called it off."] end
	return W.Lf("%s can't do it right now. Pick somebody else.", who)
end

-- The status line of the player's own ride (nil: none).
function Mod.RideText(rv)
	if not rv then return nil end
	local s, who, place = rv.state, rv.who, W.PlaceLabel(rv.dest)
	if s == "requesting" then return W.Lf("Asking %s for a summon to %s...", who, place) end
	if s == "accepted" then
		if rv.position and rv.position > 1 then return W.Lf("%s accepted. You are number %d in line.", who, rv.position) end
		return W.Lf("%s accepted. Wait for the group invite.", who)
	end
	if s == "invited" then return W.Lf("%s invited you. Accept the group invite.", who) end
	if s == "ingroup" then return W.Lf("In %s's group. Your summon to %s is next.", who, place) end
	if rv.portalUp then return W.Lf("Accept the summon to %s now.", place) end
	if s == "summoning" then return W.Lf("%s is summoning you to %s.", who, place) end
	if s == "arrived" or s == "paying" then
		local cover = UI.RaincheckLine(rv)
		if cover then return cover end
		local due = UI.PayTotal(rv)
		if due <= 0 then return W.Lf("You're in %s. Nothing to pay.", place) end
		return W.Lf("You're there. Open a trade with %s and pay %s.", rv.payto or who, money(due))
	end
	if s == "done" then
		return W.Lf("Ride to %s done.", place)
	end
	if s == "declined" then return W.Lf("%s declined. Pick another Warlock.", who) end
	if s == "timeout" then return W.Lf("%s didn't answer. Pick another Warlock.", who) end
	if s == "failed" then return W.L["The ride didn't work out. Pick another Warlock."] end
	return nil
end

---------------------------------------------------------------------------
-- Picking, asking, cancelling
---------------------------------------------------------------------------

-- Mod.Select(key): the row the player clicked. The price and place it shows now are what the player agrees to.
function Mod.Select(key)
	local service, city_, seller = tostring(key):match("^hitch:(%a+):(.):(.+)$")
	if service then
		local _, dest, price = H.Offer(seller, service, city_)
		st.sel = dest and { key = key, price = price, dest = dest, hitch = { seller, service, city_ } } or nil
		Win.state.note = nil
		return Win.Dirty()
	end
	local code, mage = tostring(key):match("^portal:(%a):(.+)$")
	local s, city = P.Offer(mage, code)
	if s then
		st.sel = { key = key, price = s.price, dest = city.place, portal = { mage, code } }
		Win.state.note = nil
		return Win.Dirty()
	end
	local v = UI.Driver(key)
	st.sel = v and { key = v.key, price = SecureMod.cardFare(v), dest = v.dest } or nil
	Win.state.note = nil
	Win.Dirty()
end

local function activeRide()
	local rv = UI.Ride()
	local bs = type(W.Booking) == "table" and W.Booking.ON == true and call(W.Booking.State) or nil
	return rv, KitMod.rideActive(rv) or type(bs) == "table" and bs.active == true
end

local PORTAL_BLOCK = W.LWords(function() return {
	gone = W.L["That Mage has gone offline"], paused = W.L["That Mage has paused for now"], offline = W.L["Not connected to WarDash's own network yet"],
	where = W.L["The game doesn't say where you are here"],
} end)
-- A summon or a portal is under way: one at a time.
local function busyNow()
	local _, active = activeRide()
	return active or P.Live() or H.Live()
end
-- What a click on the button asks for now: "request" with the driver, "portal", or nil and why not.
local function actionPlan()
	if now() < (st.holdTill or 0) or busyNow() then return nil end
	local sel = st.sel
	if not sel then return nil, W.L["Pick a summon or a portal first."] end
	if sel.hitch then
		local no, _, dest, price = H.Block(sel.hitch[1], sel.hitch[2], sel.hitch[3])
		if no then return nil, no == "gone" and W.L["They have gone off duty"] or PORTAL_BLOCK[no] or SecureMod.BLOCK_TEXT[no] or W.L["Couldn't send the request"] end
		if not samePlace(sel.dest, dest) then
			Mod.Select(sel.key)
			return nil, W.Lf("They now summon to %s. Click again to ask.", W.PlaceLabel(dest))
		end
		if price > sel.price then
			Mod.Select(sel.key)
			return nil, W.Lf("The price is now %s. Click again to ask.", money(price))
		end
		return "hitch"
	end
	if sel.portal then
		local no, s = P.Block(sel.portal[1], sel.portal[2])
		if no then return nil, PORTAL_BLOCK[no] or SecureMod.BLOCK_TEXT[no] or W.L["Couldn't send the request"] end
		if s.price > sel.price then
			Mod.Select(sel.key)
			return nil, W.Lf("The price is now %s. Click again to ask.", money(s.price))
		end
		return "portal"
	end
	local why, d = SecureMod.requestBlock(sel.key)
	if why then return nil, SecureMod.BLOCK_TEXT[why] or W.L["Couldn't send the request"] end
	if not samePlace(sel.dest, d.dest) then
		Mod.Select(d.key)
		return nil, W.Lf("They now summon to %s. Click again to ask.", W.PlaceLabel(d.dest))
	end
	local fare = SecureMod.cardFare(d)
	if fare > sel.price then
		Mod.Select(d.key)
		return nil, W.Lf("The price is now %s. Click again to ask.", money(fare))
	end
	return "request", nil, d
end

-- whispered: the secure button has sent the chat whisper.
local function runAction(plan, d, whispered)
	st.holdTill = now() + ACTION_HOLD
	local asked
	if plan == "hitch" then
		local m, why = H.Request(st.sel.hitch[1], st.sel.hitch[2], st.sel.hitch[3])
		asked = m ~= nil
		if m then m.row, Win.state.note = st.sel, nil else note(PORTAL_BLOCK[why] or SecureMod.BLOCK_TEXT[why] or W.L["Couldn't send the request"]) end
	elseif plan == "portal" then
		local m, why = P.Request(st.sel.portal[1], st.sel.portal[2])
		asked = m ~= nil
		if m then m.row, Win.state.note = st.sel, nil else note(PORTAL_BLOCK[why] or SecureMod.BLOCK_TEXT[why] or W.L["Couldn't send the request"]) end
	else
		local ride, why = call(W.RequestRide, d.key)
		asked = ride and true or false
		if not ride then note(SecureMod.BLOCK_TEXT[why or ""] or W.L["Couldn't send the request"])
		else
			Win.state.note = nil
			if not whispered and W.InCombat() then UI.Toast(W.L["Request sent. No whisper in combat."]) end
		end
	end
	if asked then W.Mod("UI.Ride").Follow() end
	Win.Refresh()
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------

local function seconds(s)
	if not s then return DASH end
	if s < 60 then return W.Lf("%d sec", s) end
	return W.Lf("%d min %d sec", math.floor(s / 60), s % 60)
end

local function rowTip(owner, r)
	GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
	GameTooltip:SetText(r.who)
	if r.hitch then
		local portal, s = r.hitch[2] == "portal", r.seller
		GameTooltip:AddLine(portal and W.Lf("Portal to %s", r.place) or W.Lf("Summon to %s", r.place), 1, 1, 1)
		GameTooltip:AddDoubleLine(W.L["Price"], money(r.price), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddDoubleLine(W.L["Waiting"], tostring(r.queue), nil, nil, nil, 1, 1, 1)
		if not portal then GameTooltip:AddDoubleLine(W.L["Clickers"], W.Lf("%d of 2", math.min(2, s.helpers)), nil, nil, nil, 1, 1, 1) end
		if s.trips then GameTooltip:AddDoubleLine(W.L["Trips done"], tostring(s.trips), nil, nil, nil, 1, 1, 1) end
		if portal then GameTooltip:AddLine(W.Lf("This Mage is in %s and comes to you to open the portal.", r.from), 0.6, 0.6, 0.6, true) end
		GameTooltip:AddLine(W.L["From the addon Hitchhiker."], 0.78, 0.72, 0.54, true)
		GameTooltip:AddLine(r.fav and W.L["Right-click: no longer a favourite"] or W.L["Right-click: make a favourite"], 0.1, 1, 0.1)
		return GameTooltip:Show()
	end
	if r.portal then
		GameTooltip:AddLine(W.Lf("Portal to %s", r.place), 1, 1, 1)
		GameTooltip:AddDoubleLine(W.L["Price"], money(r.price), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddDoubleLine(W.L["Waiting"], tostring(r.queue), nil, nil, nil, 1, 1, 1)
		GameTooltip:AddLine(W.Lf("The portal opens beside the Mage: you have to be in %s.", r.from), 0.6, 0.6, 0.6, true)
		GameTooltip:AddLine(r.fav and W.L["Right-click: no longer a favourite"] or W.L["Right-click: make a favourite"], 0.1, 1, 0.1)
		return GameTooltip:Show()
	end
	GameTooltip:AddLine(W.Lf("Summon to %s", r.place), 1, 1, 1)
	GameTooltip:AddDoubleLine(W.L["Price"], money(r.price), nil, nil, nil, 1, 1, 1)
	GameTooltip:AddDoubleLine(W.L["Status"], Mod.StatusText(r.view), nil, nil, nil, 1, 1, 1)
	GameTooltip:AddDoubleLine(W.L["Summons done"], r.summons and tostring(r.summons) or DASH, nil, nil, nil, 1, 1, 1)
	GameTooltip:AddDoubleLine(W.L["Average time"], seconds(r.avg), nil, nil, nil, 1, 1, 1)
	if r.told then GameTooltip:AddLine(W.L["Unconfirmed: another player's addon passed this on. You can ask, but they may be gone."], 0.78, 0.72, 0.54, true) end
	GameTooltip:AddLine(r.fav and W.L["Right-click: no longer a favourite"] or W.L["Right-click: make a favourite"], 0.1, 1, 0.1)
	GameTooltip:Show()
end

local function build(page, f)
	page.where = KitMod.dropdown(page, 230, function(root)
		if root.SetScrollMode then root:SetScrollMode(20 * 16) end
		local function is(v) return st.place == v end
		local function pick(v) Mod.Filter(v) Win.Refresh() end
		local places, n, low = Mod.Places(W.db.showBusy == true), 0, nil
		for _, p in ipairs(places) do
			n = n + p.n
			if p.open and (not low or p.price < low) then low = p.price end
		end
		local function row(item, count, price, look) KitMod.columns(item, 310, { { count, right = 100 }, { price, right = 8 } }, look) end
		if root.CreateTitle then row(root:CreateTitle(W.L["Location"]), W.L["Offers"], W.L["From"], "title") end
		row(root:CreateRadio(W.L["All locations"], function() return st.place == nil and st.words == nil end, function() pick(nil) end), n, low and money(low) or "-")
		local listed = false
		for _, p in ipairs(places) do
			listed = listed or p.dest == st.place
			row(root:CreateRadio(p.label, is, pick, p.dest), p.n, money(p.price), not p.open and "grey" or nil)
		end
		-- the place picked stays the filter while nobody goes there
		if st.place and not listed then row(root:CreateRadio(W.PlaceLabel(st.place), is, pick, st.place), 0, "-", "grey") end
		if st.words then root:CreateRadio(W.Lf("Search: %s", st.words), function() return true end, function() end) end
	end)
	page.where:SetPoint("TOPLEFT", f, "TOPLEFT", 66, -30)

	page.busy = KitMod.check(page, W.L["Show busy and paused"], nil, function(on) W.db.showBusy = on Win.Refresh() end)
	page.busy:SetPoint("LEFT", page.where, "RIGHT", 12, 0)

	page.again = KitMod.button(page, W.L["Refresh"], 90, function()
		local ours = Own.Ask()
		ours = H.Ask() or ours
		local ok, wait = W.Ping()
		if ok or ours then note(W.L["Asking for new prices..."])
		elseif type(wait) == "number" then note(W.Lf("Wait %d seconds before asking again.", wait))
		else note(W.L["The network is unavailable"]) end
		Win.Refresh()
	end)
	page.again:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -31)

	page.list = List.Make(page, {
		{ star = Mod.ToggleFav, w = 24 },
		{ label = W.L["Location"], w = 140, sort = "place", text = function(r) return r.place end },
		{ label = W.L["Type"], w = 60, sort = "kind", text = function(r) return r.kind end },
		{ label = W.L["Player"], w = 160, sort = "who", text = function(r) return r.fav and "|cffffd100" .. r.who .. "|r" or r.who end },
		{ label = W.L["Price"], w = 84, sort = "price", right = true, text = function(r) return money(r.price) end },
		{ label = W.L["Status"], w = 110, sort = "order", text = function(r) return r.status end },
		{ label = W.L["Summons"], w = 78, sort = "summons", right = true, text = function(r) return r.summons and tostring(r.summons) or DASH end,
			tip = W.L["Summons this Warlock has done. Their own addon reports it: a hint, not proof."] },
	}, st.sort, {
		pick = function(r, mouse)
			if mouse == "RightButton" then Mod.ToggleFav(r) else Mod.Select(r.key) end
		end,
		hover = rowTip, changed = Win.Refresh,
	})

	-- in combat, or while the secure button is not over it, the plain button asks without a whisper
	page.action = KitMod.button(page, "", 140, function()
		if busyNow() then return W.Mod("UI.Ride").Open() end
		local plan, why, d = actionPlan()
		if plan then return runAction(plan, d, false) end
		if why then note(why) Win.Refresh() end
	end)
	Win.Bar({ page.action })
	SecureMod.Cover("WarDashRequestButton", page.action, function()
		local plan, why, d = actionPlan()
		if not plan then
			if why then note(why) end
			return nil
		end
		return { plan = plan, d = d, macro = plan == "request" and SecureMod.requestMacro(d.key, d) or nil }
	end, function(p, whispered) runAction(p.plan, p.d, whispered) end, function() return not busyNow() end)
end

local function draw(page)
	local all = W.db.showBusy == true
	page.busy:SetChecked(all)
	local rows = Mod.Rows(st.place, all, nil, st.words)
	local hitch = st.sel and st.sel.hitch
	local portal = st.sel and st.sel.portal
	local hs, hdest, hprice
	if hitch then hs, hdest, hprice = H.Offer(hitch[1], hitch[2], hitch[3]) end
	local offer = portal and P.Offer(portal[1], portal[2])
	local v = st.sel and not portal and not hitch and UI.Driver(st.sel.key) or nil
	if st.sel and not (v or offer or hdest) then st.sel = nil end
	if hdest and samePlace(hdest, st.sel.dest) then st.sel.price = math.min(st.sel.price, hprice) end
	if offer then st.sel.price = math.min(st.sel.price, offer.price) end
	if v and samePlace(v.dest, st.sel.dest) then st.sel.price = math.min(st.sel.price, SecureMod.cardFare(v)) end
	page.list.Set(rows, st.sel and st.sel.key, st.words and W.Lf("No place or player called %s.", st.words)
		or st.place and W.Lf("Nothing to %s right now.", W.PlaceLabel(st.place))
		or W.L["No summons or portals right now. New ones appear here by themselves."],
		(st.place or st.words) and { W.L["Show All Locations"], function() Mod.Filter(nil) Win.Refresh() end } or nil)
	page.where.Sync(tostring(st.place) .. "|" .. tostring(st.words) .. "|" .. #rows .. "|" .. (rows[1] and rows[1].price or 0))

	local rv, active = activeRide()
	local live, trip = not active and P.Live(), not active and H.Live() and H.Mine() or nil
	local wantsPortal = offer or hdest and hitch[2] == "portal"
	page.action:SetText((active or trip and trip.service == "summon") and W.L["Show Ride"] or trip and trip.service == "food" and W.L["Show Order"]
		or (live or trip) and W.L["Show Portal"] or wantsPortal and W.L["Request Portal"] or W.L["Request Summon"])
	page.action:SetEnabled(active or live or trip ~= nil or st.sel ~= nil)
	if active then return Mod.RideText(rv) or W.L["Looking for a Warlock..."] end
	if live then return Mod.PortalText() end
	if trip then return Mod.HitchText() end
	-- (how the last one ended, until another row is picked)
	if P.Mine() and P.Mine().row == st.sel then return Mod.PortalText() end
	if H.Mine() and st.sel and H.Mine().row == st.sel then return Mod.HitchText() end
	if hdest then
		local who, place = W.ShowName(hs.name, hitch[2] == "portal" and "mage" or "driver", "as"), W.PlaceLabel(hdest)
		if hitch[2] == "portal" then return W.Lf("%s: portal to %s for %s.", who, place, money(hprice)) .. "\n" .. W.Lf("They come to you from %s.", hs.place and W.PlaceLabel(hs.place) or "?") end
		return W.Lf("%s: %s for %s", who, place, money(hprice))
	end
	if offer then
		local who, _, city = W.ShowName(offer.name, "mage", "as"), P.Offer(portal[1], portal[2])
		if not P.Near(offer) then return W.Lf("%s opens this portal in %s. Go there first.", who, W.PlaceLabel(offer.from)) end
		return W.Lf("%s: portal to %s for %s", who, W.PlaceLabel(city.place), money(offer.price))
	end
	if st.sel then
		local line = W.Lf("%s: %s for %s", v.who, W.PlaceLabel(v.dest), money(SecureMod.cardFare(v)))
		local d = W.drivers[v.key]
		return d and d.told == true and line .. "\n" .. W.L["Another player passed this on. They may be gone."] or line
	end
	if Mod.PortalText() then return Mod.PortalText() end
	if Mod.HitchText() then return Mod.HitchText() end
	if Mod.RideText(rv) then return Mod.RideText(rv) end
	if W.RulesetSure() == nil then return W.L["Pick your server type in Settings to see the right Warlocks."] end
	if #rows == 0 then return "" end
	return W.Plural(#rows, "%d offer listed", "%d offers listed") .. ". " .. W.L["Pick one to request it."]
end

Win.Page({ id = "travel", label = W.L["Travel"], icon = "Spell_Shadow_Twilight", build = build, draw = draw, open = function() Own.Ask() H.Ask() end })

---------------------------------------------------------------------------
-- Opening it on something
---------------------------------------------------------------------------

-- The filter: a place, or words, or neither. Net.RingRider reads the place from UI.state and asks for it first.
function Mod.Filter(place, words)
	st.place, st.words = place, words
	UI.state.filter = place and { place = place } or nil
end

-- One Warlock, picked, among the others who go there.
function Mod.ShowDriver(key)
	local v = UI.Driver(key)
	Mod.Filter(v and v.dest)
	if v then Mod.Select(v.key) end
	if not v then note(SecureMod.BLOCK_TEXT.gone) end
	Win.Show("travel")
end

-- One Mage's portals.
function Mod.ShowMage(key)
	local s = P.Sellers()[key]
	Mod.Filter(nil, s and s.name)
	local rows = s and Mod.Rows(nil, true, { key = "place" }, s.name) or {}
	st.sel = nil
	if rows[1] then Mod.Select(rows[1].key) else Mod.Filter() note(W.L["That Mage isn't offering portals any more."]) end
	Win.Show("travel")
end

-- The summons and portals to a place or a zone, the cheapest picked that can be had from here.
function Mod.ShowPlace(place)
	Mod.Filter(place)
	local rows = Mod.Rows(place, false, { key = "price" })
	-- (a favourite stands first in the table, but only the player picks a dearer one)
	local first
	for _, r in ipairs(rows) do
		if not r.grey and (not first or r.price < first.price or r.price == first.price and r.order < first.order) then first = r end
	end
	first = first or rows[1]
	if first then Mod.Select(first.key) else st.sel = nil end
	Win.Show("travel")
end

function Mod.Search(words)
	Mod.Filter(nil, words)
	st.sel = nil
	Win.Show("travel")
end
