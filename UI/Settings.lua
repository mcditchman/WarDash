-- Module: UI.Settings
-- Purpose: The Settings tab: one checkbox per saved switch and the server type (Options), and the words of the messages
--   (UI.Messages).
-- API: Mod.ROWS, Mod.ShowMessages(on)
--
local _, W = ...
local Mod = W.Module("UI.Settings", { "UI.Kit", "UI.Window", "UI.Messages" })
local KitMod, Win, Messages = W.Mod("UI.Kit"), W.Mod("UI.Window"), W.Mod("UI.Messages")
local text = KitMod.text
local DR, Eats = W.Drive, W.Eats

-- a switch in W.db; other: saved as "off"
local function saved(key, other)
	return function() return (W.db[key] == true) ~= (other == true) end, function(on)
		W.db[key] = on ~= (other == true)
		W.Fire("SETTINGS", key)
	end
end
-- a switch of the summoning engine
local function option(key)
	return function() return DR.Opt(key) == true end, function(on)
		DR.SetOpt(key, on)
		W.Fire("SETTINGS", key)
		DR.Changed()
	end
end
local function row(label, tip, get, set) return { label = label, tip = tip, get = get, set = set } end

local ROWS = W.LWords(function() return {
	{ title = W.L["General"],
		row(W.L["Sounds"], nil, saved("sound")),
		row(W.L["Minimap button"], nil, saved("minimapHidden", true)),
		row(W.L["Hide other players' names"], W.L["For streaming: the window shows Rider 1 and Driver 2 instead."], saved("streamHide")),
		row(W.L["Share Warlocks with my guild and group"], W.L["Asks and answers hidden messages about who is summoning, so more Warlocks are found."], saved("groupShare")) },
	{ title = W.L["Taking summons and food"],
		row(W.L["Show sellers from Hitchhiker"], W.L["Lists the Mages and Warlocks of another addon, Hitchhiker. WarDash only listens in its hidden channel. It sends hidden messages to the seller you pick, and asks sellers it met lately whether they are on duty."],
			function() return W.Hitch.On() end, function(on) W.Hitch.SetOn(on) end),
		row(W.L["Accept my Warlock's group invite"], W.L["Only the invite of the Warlock you asked."], saved("autoAccept")),
		row(W.L["Leave the group after I paid"], nil, saved("autoLeave")),
		row(W.L["Whisper a thank-you after a ride"], nil, saved("thankWhisper")),
		row(W.L["Food and water deliveries"], W.L["Off: no Mages are listed and none can order from you."], function() return Eats.IsOn() end, function(on) Eats.SetOn(on) end) },
	{ title = W.L["Selling summons"],
		row(W.L["Invite riders by itself"], W.L["Off: click Invite for each rider in My Services."], option("autoInvite")),
		row(W.L["Answer summon requests in public chat"], W.L["One whisper to a player who clearly asks for a summon to your place."], option("autoReply")),
		row(W.L["Accept a rider's payment"], W.L["Accepts the trade when it holds the right amount."], option("autoTrade")),
		row(W.L["Remind riders to pay"], nil, option("remindPay")),
		row(W.L["Remove riders from the group after they paid"], nil, option("kickAfter")),
		row(W.L["Block riders who leave without paying"], nil, option("autoBlock")),
		row(W.L["Pause while I'm away, flying or in an instance"], nil, option("autoPause")) },
} end)
Mod.ROWS = ROWS

local TYPES = { "PvE", "PvP", "RP", "RPPvP", "HC" }
local REGIONS = { "US", "EU" }

local function buildOptions(page)
	local p = CreateFrame("Frame", nil, page)
	p:SetAllPoints()
	p.checks = {}
	-- two columns: the player's own switches left, selling right
	local at = { { 8, -8 }, { 8, -8 }, { 350, -8 } }
	local y
	for g, group in ipairs(ROWS) do
		local x = at[g][1]
		y = g == 2 and y - 14 or at[g][2]
		local head = text(p, "GameFontNormal")
		head:SetPoint("TOPLEFT", x, y)
		head:SetText(group.title)
		y = y - 20
		for _, r in ipairs(group) do
			local c = KitMod.check(p, r.label, r.tip, function(on) r.set(on) Win.Refresh() end)
			c:SetPoint("TOPLEFT", x, y)
			c.row = r
			p.checks[#p.checks + 1] = c
			y = y - 26
		end
		if g == 1 then
			local label = text(p, "GameFontNormalSmall")
			label:SetPoint("TOPLEFT", x, y - 8)
			label:SetText(W.L["Server type"])
			p.realm = KitMod.dropdown(p, 130, function(root)
				for _, region in ipairs(REGIONS) do
					for _, t in ipairs(TYPES) do
						root:CreateRadio(region .. " " .. t, function(v) return W.RulesetKnown() == v end, function(v) W.SetRuleset(v) Win.Refresh() end, region .. "-" .. t)
					end
				end
			end)
			if p.realm.SetDefaultText then p.realm:SetDefaultText(W.L["Choose..."]) end
			p.realm:SetPoint("LEFT", label, "RIGHT", 10, 0)
			KitMod.tip(p.realm, W.L["Server type"], W.L["WarDash finds this by itself on most servers. Players on another type can't group or trade with you."])
			y = y - 32
		end
	end
	return p
end

function Mod.ShowMessages(on)
	Win.state.messages = on == true
	Win.Dirty()
end

Win.Page({ id = "settings", label = W.L["Settings"], icon = "Trade_Engineering",
	build = function(page, f)
		page.options, page.messages = buildOptions(page), Messages.build(page)
		page.half = KitMod.switch(page, f, { { false, W.L["Options"] }, { true, W.L["Messages"] } }, function(on) Mod.ShowMessages(on) Win.Refresh() end)
		page.toOptions, page.toMessages = page.half.buttons[1], page.half.buttons[2]
	end,
	draw = function(page)
		local on = Win.state.messages == true
		page.options:SetShown(not on)
		page.messages:SetShown(on)
		page.half.Sync(on)
		if on then return Messages.draw(page.messages) end
		for _, c in ipairs(page.options.checks) do c:SetChecked(c.row.get()) end
		page.options.realm.Sync(tostring(W.RulesetKnown()))
		return ""
	end })
