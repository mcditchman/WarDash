-- Module: UI.Alerts
-- Purpose: What the player is told while the window is closed: the steps of their own ride and order, riders and buyers who ask, and
--   what the engine wants said. A chat line each (UI.Toast); arriving with something to pay opens the small window (UI.Ride).
--
local _, W = ...
W.Module("UI.Alerts", { "UI.Kit", "UI.Travel", "UI.Window", "UI.Ride" })
local Travel, Win, Ride = W.Mod("UI.Travel"), W.Mod("UI.Window"), W.Mod("UI.Ride")
local UI = W.UI
local DR, Eats = W.Drive, W.Eats

local last, opened
W.Listen("RIDE", function()
	local rv = UI.Ride()
	local line = Travel.RideText(rv)
	if not rv or line == last then return end
	last = line
	local urgent = rv.portalUp or rv.state == "arrived" or rv.state == "invited"
	if line and rv.state ~= "requesting" then
		if urgent then W.Sound("found") end
		if urgent or not (Win.IsShown() or Ride.IsShown()) then UI.Toast(line, urgent and "now" or "info") end
	end
	if rv.state == "arrived" and opened ~= rv.id and UI.PayTotal(rv) > 0 then
		opened = rv.id
		W.AfterCombat(function() if UI.Ride() and UI.Ride().state == "arrived" then Ride.Open() end end)
	end
end)
W.Listen("TRADE_STRANGER", function(who)
	local rv = UI.Ride()
	if rv then UI.Toast(W.Lf("Don't pay %s: pay %s.", W.ShowName(tostring(who), "driver", "as"), rv.payto or rv.who), "warn") end
end)
W.Listen("FAV_ONLINE", function(d, n)
	if n > 1 then UI.Toast(W.Plural(n, "%d favourite is summoning now.", "%d favourites are summoning now."))
	else UI.Toast(W.Lf("%s is summoning to %s.", W.ShowName(d.name, "driver", "as"), W.PlaceLabel(d.dest))) end
end)

W.Listen("DRIVE_ALERT", function(line, kind)
	UI.Toast(line, kind == "portal" and "now" or kind)
	W.Sound("alert")
end)
W.Listen("DRIVE_REQUEST", function(c)
	UI.Toast(W.Lf("%s wants a summon.", W.ShowName(c.name, "rider", "as")))
	W.Sound("lead")
end)
W.Listen("DRIVE_PAID", function(name, copper)
	UI.Toast(W.Lf("%s paid %s.", W.ShowName(tostring(name), "rider", "as"), W.Money(copper)))
	W.Sound("coin")
end)
W.Listen("DRIVE_BLOCKED", function(name, _, auto)
	if auto then UI.Toast(W.Lf("%s left without paying and is blocked. Undo: %s", W.ShowName(tostring(name), "rider", "as"), "/wardash drive unblock " .. tostring(name))) end
end)

W.Listen("EATS", function(what, id)
	if what == "offer" then
		local o = Eats.Order(id)
		if not o then return end
		UI.Toast(W.Lf("%s ordered food or water. Answer in My Services.", W.ShowName(tostring(o.buyerName or "?"), "rider", "as")), "now")
		W.Sound("lead")
		W.AfterCombat(function() if #Eats.Offers() > 0 and not Win.IsShown() then Win.Show("services") end end)
	elseif what == "accepted" or what == "ended" or what == "delivered" then
		local o = Eats.Order(id)
		if o and o.role == "buyer" and not Win.IsShown() then UI.Toast(Eats.StatusText(o)) end
	end
end)

local P, portalLine = W.Portals, nil
W.Listen("PORTALS", function(what, id)
	if what == "asked" then
		local o = P.Order(id)
		UI.Toast(W.Lf("%s wants a portal to %s. Answer in My Services.", W.ShowName(o.name, "rider", "as"), W.PlaceLabel(o.city.place)), "now")
		W.Sound("lead")
		W.Mod("UI.Services").ShowPortals(true)
		W.AfterCombat(function() if #P.Orders() > 0 and not Win.IsShown() then Win.Show("services") end end)
	elseif what == "stranger" then
		UI.Toast(W.Lf("Don't pay %s: pay %s.", W.ShowName(id, "mage", "as"), W.ShowName(P.Mine().name, "mage", "as")), "warn")
	elseif what == "order" then
		local line, m = Travel.PortalText(), P.Mine()
		if line == portalLine then return end
		portalLine = line
		if not m or m.state == "asking" then return end
		local urgent = m.state == "accepted"
		if urgent then W.Sound("found") end
		if urgent or not (Win.IsShown() or Ride.IsShown()) then UI.Toast(line, urgent and "now" or "info") end
	end
end)

local H, hitchLine = W.Hitch, nil
W.Listen("HITCH", function(what, name)
	local m = H.Mine()
	if what == "stranger" then
		return UI.Toast(W.Lf("Don't pay %s: pay %s.", W.ShowName(name, "mage", "as"), W.ShowName(m.name, "mage", "as")), "warn")
	elseif what ~= "order" then return end
	-- (the minutes left count down in the window, not in chat)
	local step = m and table.concat({ m.id, m.state, tostring(m.ahead), tostring(m.here), tostring(m.openAt), tostring(m.box), tostring(m.landed), tostring(m.full) }, "|")
	if step == hitchLine then return end
	hitchLine = step
	if not m or m.state == "asking" or m.state == "cancelled" then return end
	local urgent = m.state == "accepted"
	if urgent then W.Sound("found") end
	if urgent or not (Win.IsShown() or Ride.IsShown()) then UI.Toast(Travel.HitchText(), urgent and "now" or "info") end
	if m.landed and urgent then W.AfterCombat(function() if H.Live() then Ride.Open() end end) end
end)

---------------------------------------------------------------------------
-- Wuber, Wyft and WarDash answer the same messages: only one may run
---------------------------------------------------------------------------

local function loaded(name)
	local fn = type(C_AddOns) == "table" and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	return type(fn) == "function" and W.Plain(fn(name)) == true
end
StaticPopupDialogs["WARDASH_OTHER"] = {
	text = "%s", button1 = YES or "Yes", button2 = NO or "No", timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
	OnAccept = function()
		local off = type(C_AddOns) == "table" and C_AddOns.DisableAddOn or DisableAddOn
		for _, n in ipairs({ "Wuber", "Wyft" }) do if loaded(n) then off(n) end end
		ReloadUI()
	end,
}
W.OnLogin(function()
	local on = {}
	for _, n in ipairs({ "Wuber", "Wyft" }) do if loaded(n) then on[#on + 1] = n end end
	if #on == 0 then return end
	W.After(3, function()
		StaticPopup_Show("WARDASH_OTHER", W.Lf("WarDash and %s use the same network and get in each other's way. Turn %s off and reload?", table.concat(on, ", "), table.concat(on, ", ")))
	end)
end)
-- (a raid summon run set up in Wuber has no screen here: back to selling)
W.OnLogin(function() if DR.Mode() == "raid" then DR.SetMode("sell") end end)
