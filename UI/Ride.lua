-- Module: UI.Ride
-- Purpose: The small window of the summon or portal the player asked for: the steps, what to do now, Cancel, and what to do when it
--   fell through. It opens with the request (Travel closes), can be dragged and closed, and comes back on arrival or from the
--   minimap button. Closing it changes nothing about the ride.
-- API: Mod.Open(), Mod.Close(), Mod.IsShown(), Mod.Live(), Mod.Follow(), Mod.Refresh(), Mod.View()
--
local _, W = ...
local Mod = W.Module("UI.Ride", { "UI.Kit", "UI.Secure", "UI.Window", "UI.Travel" })
local KitMod, SecureMod, Win, Travel = W.Mod("UI.Kit"), W.Mod("UI.Secure"), W.Mod("UI.Window"), W.Mod("UI.Travel")
local UI, P, H = W.UI, W.Portals, W.Hitch
local text, now, money = KitMod.text, KitMod.now, KitMod.money

local WIDTH, HEIGHT, STEPS = 300, 262, 5
local HOLD = 1       -- s after opening in which Cancel does nothing: the second half of a double-click on Request
local DONE_FOR = 10  -- s a finished trip stays
local FAILED = { declined = true, timeout = true, failed = true, refused = true, closed = true }
local f, holdTill, doneAt

---------------------------------------------------------------------------
-- What it shows
---------------------------------------------------------------------------

-- cur: the step the player is at (STEPS + 1: all done); now: that step's words
local function rideSteps(rv)
	local s, due = rv.state, UI.PayTotal(rv)
	local paid = due > 0 and W.Lf("Pay %s", money(due)) or W.L["Nothing to pay"]
	local steps = { W.L["Requested"], W.L["Accepted"], W.L["Join the group"], W.L["Take the summon"], paid }
	if s == "requesting" then return steps, 2, W.L["Waiting for an answer"] end
	if s == "accepted" then
		local ahead = (rv.position or 1) - 1
		return steps, 3, ahead > 0 and W.Plural(ahead, "In line: %d ahead of you", "In line: %d ahead of you") or W.L["Wait for the group invite"]
	end
	if s == "invited" then return steps, 3, W.L["Accept the group invite"] end
	if s == "ingroup" then return steps, 4, W.L["Wait for your summon"] end
	if rv.portalUp then return steps, 4, W.L["Accept the summon"] end
	if s == "summoning" then return steps, 4, W.L["You're being summoned"] end
	if s == "arrived" or s == "paying" then return steps, 5 end
	if s == "done" then
		steps[5] = rv.raw.unpaid and W.L["Not paid"] or (rv.price or 0) > 0 and W.L["Paid"] or W.L["Nothing to pay"]
		return steps, STEPS + 1
	end
	-- it fell through: at the answer, or later when the Warlock had said yes
	return steps, rv.raw.acceptedAt and 3 or 2, rv.raw.acceptedAt and W.L["It didn't work out"] or s == "declined" and W.L["Declined"] or W.L["No answer"]
end

local function portalSteps(m)
	local steps = { W.L["Requested"], W.L["Accepted"], W.L["Join the group"], W.Lf("Meet in %s and pay", W.PlaceLabel(m.from)), W.L["Click the portal"] }
	if m.state == "asking" then return steps, 2, W.L["Waiting for an answer"] end
	if m.state == "accepted" then
		if m.openAt then return steps, 5, W.L["Click the portal now"] end
		if not W.InGroupWith(m.key) then return steps, 3, W.L["Accept the group invite"] end
		if not m.full then return steps, 4, W.Lf("Meet in %s and pay %s", W.PlaceLabel(m.from), money(m.price - m.paid)) end
		return steps, 5, W.L["Stay beside the Mage"]
	end
	if m.state == "done" then return steps, STEPS + 1 end
	if m.joined or m.paid > 0 then return steps, 3, W.L["It didn't work out"] end
	return steps, 2, m.state == "timeout" and W.L["No answer"] or W.L["Declined"]
end

-- with a seller from Hitchhiker: a Mage comes to the player
local function hitchSteps(m)
	local s, owes = m.service, math.max(0, m.price - m.paid)
	local pay = W.Lf("Pay %s", money(owes > 0 and owes or m.price))
	local steps = s == "summon" and { W.L["Requested"], W.L["Accepted"], W.L["Join the group"], W.L["Take the summon"], pay }
		or s == "portal" and { W.L["Requested"], W.L["Accepted"], W.L["Join the group"], W.Lf("Pay %s when they arrive", money(m.price)), W.L["Click the portal"] }
		or { W.L["Requested"], W.L["Accepted"], W.L["Wait for your Mage"], W.L["Open a trade"], pay }
	if m.state == "asking" then return steps, 2, W.L["Waiting for an answer"] end
	if m.state == "done" then return steps, STEPS + 1 end
	if m.state ~= "accepted" then
		if m.state == "failed" then return steps, 3, W.L["It didn't work out"] end
		return steps, 2, m.state == "timeout" and W.L["No answer"] or W.L["Declined"]
	end
	if m.landed then return steps, 5 end
	if (m.ahead or 0) > 0 then return steps, 3, W.Plural(m.ahead, "In line: %d ahead of you", "In line: %d ahead of you") end
	local min = Travel.minutes(m)
	local coming = min and W.Lf("On the way, about %d min", min) or W.L["On the way to you"]
	if s == "food" then return steps, m.here and 4 or 3, m.here and W.L["Open a trade with your Mage"] or coming end
	if s == "portal" and m.openAt then return steps, 5, W.L["Click the portal now"] end
	if not W.InGroupWith(m.key) then return steps, 3, W.L["Accept the group invite"] end
	if s == "summon" then return steps, 4, m.box and W.L["Accept the summon"] or (m.castAt or m.openAt) and W.L["You're being summoned"] or W.L["Wait for your summon"] end
	if m.full then return steps, 5, W.L["Stay beside the Mage"] end
	return steps, 4, m.here and pay or coming
end
local HITCH_TITLE = W.LWords(function() return { summon = W.L["Your Summon"], portal = W.L["Your Portal"], food = W.L["Your Order"] } end)
local function hitchView(m)
	local steps, cur, line = hitchSteps(m)
	return { kind = "hitch", id = m.id, live = H.Live(), failed = FAILED[m.state], done = m.state == "done", steps = steps, cur = cur, line = line, service = m.service,
		title = HITCH_TITLE[m.service], place = m.place, price = m.price, who = W.ShowName(m.name, m.service == "summon" and "driver" or "mage", "as"), say = Travel.HitchText(),
		canCancel = H.Live(), landed = m.landed ~= nil }
end

-- The trip to show: a live one before one that ended. nil: none (also once the player cancelled it).
function Mod.View()
	local rv, m = UI.Ride(), P.Mine()
	local live = KitMod.rideActive(rv)
	local h = H.Mine()
	if h and (H.Live() or not live and not P.Live() and (h.state == "done" or FAILED[h.state]) and h.at > math.max(m and m.at or 0, rv and rv.at or 0)) then return hitchView(h) end
	if rv and (live or not P.Live()) and (live or rv.state == "done" or FAILED[rv.state]) and not (m and not live and m.at > (rv.at or 0)) then
		local steps, cur, line = rideSteps(rv)
		return { kind = "ride", rv = rv, id = rv.id, live = live, failed = FAILED[rv.state], done = rv.state == "done", steps = steps, cur = cur, line = line,
			title = W.L["Your Summon"], place = rv.dest, price = rv.price or 0, who = rv.who, say = Travel.RideText(rv), canCancel = live and KitMod.cancellable(rv) }
	end
	if m and (P.Live() or m.state == "done" or FAILED[m.state]) then
		local steps, cur, line = portalSteps(m)
		return { kind = "portal", id = m.id, live = P.Live(), failed = FAILED[m.state], done = m.state == "done", steps = steps, cur = cur, line = line,
			title = W.L["Your Portal"], place = m.city.place, price = m.price, who = W.ShowName(m.name, "mage", "as"), say = Travel.PortalText(), canCancel = P.Live() }
	end
end

function Mod.Live()
	local v = Mod.View()
	return v ~= nil and v.live
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------

local function cancelPlan()
	if now() < (holdTill or 0) then return nil end
	local v = Mod.View()
	if not (v and v.canCancel) then return nil end
	return { kind = v.kind, macro = v.kind == "ride" and SecureMod.cancelMacro(v.rv) or nil }
end
-- whispered: the secure button has told the Warlock in chat
local function cancel(plan, whispered)
	if plan.kind == "ride" then SecureMod.doCancel(whispered)
	elseif plan.kind == "hitch" then H.Cancel() UI.Toast(Travel.HitchText())
	else P.Cancel() UI.Toast(W.L["The portal was cancelled."]) end
	Mod.Refresh()
	Win.Refresh()
end

local function findAnother()
	local v = Mod.View()
	Mod.Close()
	if v and v.service == "food" then return Win.Show("provisions") end
	Travel.Filter(v and v.place)
	Travel.state.sel = nil
	Win.Show("travel")
end

local function build()
	f = CreateFrame("Frame", "WarDashRideFrame", UIParent, "ButtonFrameTemplate")
	Mod.frame = f
	f:Hide()
	f:SetSize(WIDTH, HEIGHT)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		W.db.ridePos = { point, rel, x, y }
	end)
	local p = W.db.ridePos
	if type(p) == "table" and type(p[1]) == "string" and type(p[2]) == "string" and tonumber(p[3]) and tonumber(p[4]) then
		f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		f:SetPoint("RIGHT", UIParent, "RIGHT", -280, 60)
	end
	if ButtonFrameTemplate_HidePortrait then ButtonFrameTemplate_HidePortrait(f) end
	f.Inset:ClearAllPoints()
	f.Inset:SetPoint("TOPLEFT", 10, -26)
	f.Inset:SetPoint("BOTTOMRIGHT", -6, 30)

	local body = CreateFrame("Frame", nil, f)
	body:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 0, 0)
	body:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", 0, 0)
	body:SetFrameLevel(f.Inset:GetFrameLevel() + 2)
	f.trip = text(body, "GameFontNormalLarge")
	f.trip:SetPoint("TOPLEFT", 12, -10)
	f.trip:SetWidth(WIDTH - 40)
	f.who = text(body)
	f.who:SetPoint("TOPLEFT", 12, -30)
	f.who:SetWidth(WIDTH - 40)
	f.steps = {}
	for i = 1, STEPS do
		local y = -50 - (i - 1) * 20
		local s = { icon = body:CreateTexture(nil, "ARTWORK"), text = text(body) }
		s.icon:SetSize(14, 14)
		s.icon:SetPoint("TOPLEFT", 12, y - 1)
		s.text:SetPoint("TOPLEFT", 32, y - 2)
		s.text:SetWidth(WIDTH - 60)
		f.steps[i] = s
	end
	f.say = text(body, "GameFontNormalSmall")
	f.say:SetPoint("TOPLEFT", 12, -156)
	f.say:SetWidth(WIDTH - 40)
	f.say:SetWordWrap(true)
	f.say:SetJustifyV("TOP")

	-- in combat, or while the secure button is not over it, the plain button cancels without a whisper
	f.action = KitMod.button(f, "", 130, function()
		local v = Mod.View()
		if v and v.failed then return findAnother() end
		if not (v and v.live) then return Mod.Close() end
		local plan = cancelPlan()
		if plan then cancel(plan, false) end
	end)
	f.action:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 5)
	SecureMod.Cover("WarDashCancelButton", f.action, cancelPlan, cancel, function()
		local v = Mod.View()
		return v ~= nil and v.canCancel == true
	end)
	f:SetScript("OnHide", function() W.Safe("secure buttons", SecureMod.SyncCovers) end)
	local since = 0
	f:SetScript("OnUpdate", function(_, dt)
		since = since + dt
		if since >= 0.5 then
			since = 0
			W.Safe("ride window", Mod.Refresh)
		end
	end)
end

local ICON = {
	done = "Interface\\RaidFrame\\ReadyCheck-Ready", failed = "Interface\\RaidFrame\\ReadyCheck-NotReady", now = "Interface\\ChatFrame\\ChatFrameExpandArrow",
}
function Mod.Refresh()
	if not Mod.IsShown() then return end
	local v = Mod.View()
	if v and v.done then doneAt = doneAt or now() else doneAt = nil end
	if not v or (doneAt and now() - doneAt >= DONE_FOR) then return Mod.Close() end
	f:SetTitle(v.title)
	f.trip:SetText(W.PlaceLabel(v.place) .. "  " .. money(v.price))
	f.who:SetText(v.who)
	for i, s in ipairs(f.steps) do
		local kind = i < v.cur and "done" or i == v.cur and (v.failed and "failed" or "now") or nil
		s.icon:SetShown(kind ~= nil)
		if kind then s.icon:SetTexture(ICON[kind]) end
		s.text:SetText(i == v.cur and v.line or v.steps[i])
		if kind == "now" then s.text:SetTextColor(1, 1, 1) elseif kind == "failed" then s.text:SetTextColor(1, 0.3, 0.3)
		elseif kind then s.text:SetTextColor(0.6, 0.8, 0.6) else s.text:SetTextColor(0.5, 0.5, 0.5) end
	end
	f.say:SetText(v.say or "")
	f.action:SetText(v.failed and W.L["Find Another"] or not v.live and W.L["Close"] or v.landed and W.L["I Have Paid"]
		or (v.kind == "ride" or v.service == "summon") and W.L["Cancel Ride"] or v.service == "food" and W.L["Cancel Order"] or W.L["Cancel Portal"])
	f.action:SetShown(not v.live or v.canCancel == true)
	SecureMod.SyncCovers()
end

function Mod.IsShown() return f ~= nil and f:IsShown() == true end
function Mod.Close() if f then f:Hide() end end

-- Shows the trip under way, or how it ended; false when there is none.
function Mod.Open()
	if not Mod.View() then return false end
	if not f then build() end
	if not f:IsShown() then holdTill, doneAt = now() + HOLD, nil end
	f:Show()
	f:Raise()
	Mod.Refresh()
	return true
end

-- (after a request: this window instead of the big one)
function Mod.Follow()
	if Mod.Open() then Win.Toggle(false) end
end

W.Listen("RIDE", function() W.Safe("ride window", Mod.Refresh) end)
W.Listen("PORTALS", function() W.Safe("ride window", Mod.Refresh) end)
W.Listen("HITCH", function() W.Safe("ride window", Mod.Refresh) end)
-- a ride goes on after /reload
W.OnLogin(function() W.After(3, function() if Mod.Live() then W.AfterCombat(function() if Mod.Live() then Mod.Open() end end) end end) end)
