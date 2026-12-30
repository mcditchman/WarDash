-- Module: UI.Messages
-- Purpose: The Messages half of the Settings tab: every line WarDash writes for the player, with what it says, a box to change it, how
--   the other player reads it, and the switch of those that can go by themselves. The words are checked and saved by the engine
--   (DR.SetTemplate) or by Core.Messages.
-- API: Mod.build(parent, f), Mod.draw(p) -> status line, Mod.Kinds(), Mod.Save(), Mod.state
--
local _, W = ...
local Mod = W.Module("UI.Messages", { "UI.Kit", "UI.List", "UI.Window", "Core.Messages" })
local KitMod, List, Win = W.Mod("UI.Kit"), W.Mod("UI.List"), W.Mod("UI.Window")
local text = KitMod.text
local DR, Eats, M = W.Drive, W.Eats, W.Messages
local st = { drafts = {}, sort = { key = "order", desc = false } }
Mod.state = st

local function line(kind) return { get = function() return DR.LineOn(kind) end, set = function(on) DR.SetLineOn(kind, on) end } end

-- The sections of the list. All of them show on every character: the words are the account's, so they can be written anywhere.
local SECTIONS = W.LWords(function() return {
	{ "all", W.L["When you take a summon"] },
	{ "sell", W.L["When you summon others"] },
	{ "mage", W.L["When you sell food or portals"] },
} end)

-- { kind, its section, name, when it goes, the {words} worth offering (Core.Messages has its own), the switch that sends it }
local SELL = { "name", "dest", "price", "service" }
local KINDS = W.LWords(function() return {
	{ "advert", "sell", W.L["Advert"], W.L["Posted in public chat when you click Advertise."], { "dest", "price", "keyword", "service", "guild" } },
	{ "reply", "sell", W.L["Answer to a public request"], W.L["Whispered by itself, once, to a player who asks for a summon to your place in public chat."], nil,
		{ get = function() return DR.Opt("autoReply") == true end, set = function(on) DR.SetOpt("autoReply", on) DR.Changed() end } },
	{ "offer", "sell", W.L["Invite from public chat"], W.L["Whispered with your click, to a player from public chat you invited."], SELL },
	{ "price", "sell", W.L["Price"], W.L["Whispered with your click, when somebody asks what it costs."], { "dest", "price", "keyword", "service" } },
	{ "where", "sell", W.L["Where to?"], W.L["Whispered with your click, when a rider didn't say where they want to go."], { "places", "name", "service" } },
	{ "busy", "sell", W.L["Already in a group"], W.L["Whispered with your click, when a rider can't be invited."], { "name", "keyword", "service" } },
	{ "next", "sell", W.L["You're next"], W.L["Whispered to the first rider waiting for room in your group. It only ever goes by itself."], { "name", "dest", "price" }, line("next") },
	{ "greet", "sell", W.L["Greeting"], W.L["Whispered when you start a rider's summon."], { "name", "dest", "price", "payto", "service" }, line("greet") },
	{ "pay", "sell", W.L["Please pay"], W.L["Whispered to a rider who landed and hasn't paid yet."], { "name", "price", "payto", "dest", "service" }, line("pay") },
	{ "short", "sell", W.L["Paid too little"], W.L["Whispered with your click, when the trade was short."], { "name", "paid", "due", "price" } },
	{ "thanks", "sell", W.L["Thanks for paying"], W.L["Whispered with your click, when a rider has paid."], { "name", "dest", "paid", "service" } },
	{ "tip", "sell", W.L["Thanks for the tip"], W.L["Whispered with your click, when a rider paid more than your price."], { "name", "dest", "paid", "service" } },
	{ "refuse", "sell", W.L["Blocked player"], W.L["Whispered with your click, to a player on your blocked list who asks again."], { "name", "reason", "service" } },
	{ "foodad", "mage", W.L["Food and water advert"], W.L["Posted in public chat when you click Advertise."] },
	{ "portalad", "mage", W.L["Portal advert"], W.L["Posted in public chat when you click Advertise."] },
	{ "thankyou", "all", W.L["Thank-you to my Warlock"], W.L["Whispered by itself, after a ride you paid for."], nil,
		{ get = function() return W.db.thankWhisper == true end, set = function(on) W.db.thankWhisper = on W.Fire("SETTINGS", "thankWhisper") end } },
	{ "cancel", "all", W.L["Ride cancelled"], W.L["Whispered to your Warlock when you click Cancel Ride."] },
} end)
local ABOUT = W.LWords(function() return {
	name = W.L["the rider's name"], dest = W.L["where you summon to"], price = W.L["your price"], service = W.L["the name riders see"],
	guild = W.L["your guild"], keyword = W.L["the word riders whisper you"], paid = W.L["what they paid"], due = W.L["what they still owe"],
	reason = W.L["why they are blocked"], payto = W.L["who gets the gold"], places = W.L["every place you summon to"],
	cities = W.L["the cities you ticked"], driver = W.L["the Warlock's name"], request = W.L["what they whisper back to you"],
} end)

function Mod.Kinds()
	local out = {}
	for i, k in ipairs(KINDS) do
		out[i] = { key = k[1], section = k[2], order = i, label = k[3], when = k[4], words = k[5] or M.KINDS[k[1]].words, auto = k[6], ours = M.KINDS[k[1]] ~= nil, ours_max = M.KINDS[k[1]] and M.KINDS[k[1]].max }
	end
	return out
end

local function price() return tonumber(W.Char().price) or W.MIN_PRICE end

-- The built-in words, and the ones in use. The advert's are the line it posts, with its place and fare as {words}, so an edited
-- advert still follows them.
local function default(k)
	if k.ours then return M.KINDS[k.key].default end
	if k.key ~= "advert" then return DR.TEMPLATES[k.key] end
	local t = DR.DefaultAdvertLine()
	for word, value in pairs({ dest = DR.Dest(), price = W.Money(DR.EffectivePrice()) }) do
		local a, b = t:find(value, 1, true)
		if a then t = t:sub(1, a - 1) .. "{" .. word .. "}" .. t:sub(b + 1) end
	end
	return t
end
local function own(k)
	if k.ours then return M.IsOwn(k.key) and M.Get(k.key) or nil end
	local t = type(DR.db.templates) == "table" and DR.db.templates[k.key]
	return type(t) == "string" and t ~= "" and t or nil
end
local function inUse(k) return own(k) or default(k) end

-- As a made-up rider (or Warlock) reads it.
local function preview(k, words)
	local fare = price()
	if k.ours then
		local dest = DR.Dest()
		local place = W.ExactPlace(dest)
		return W.Clean(M.Fill(words, { dest = dest, request = "summon " .. (place and place.short or dest), driver = "Bea", cities = W.Portals.AdvertCities(),
			price = W.Money(k.key == "foodad" and Eats.Fee() or k.key == "portalad" and W.Portals.Price() or DR.EffectivePrice()) }), 400)
	end
	local paid = k.key == "tip" and math.floor(fare * 1.2) or k.key == "short" and math.floor(fare * 0.6) or fare
	return DR.Text(k.key, { name = "Dan Rider", key = "dan rider", price = fare, paid = paid, state = "arrived",
		reason = W.L["you left without paying last time"], summoner = W.Me() }, words)
end

-- A {word} nothing fills in would be sent as it stands.
local function unknown(k, words)
	local known = {}
	for _, w in ipairs(k.ours and k.words or DR.PLACEHOLDERS) do known[w] = true end
	for w in words:gmatch("{([^{}]*)}") do if not known[w] then return "{" .. w .. "}" end end
end

local picked
function picked()
	local kinds = Mod.Kinds()
	for _, k in ipairs(kinds) do if k.key == st.kind then return k, kinds end end
	st.kind = DR.IsWarlock() and "advert" or Eats.IsMage() and "foodad" or "thankyou"
	return picked()
end

local function put(k, words)
	if k.ours then return M.Set(k.key, words) end
	return DR.SetTemplate(k.key, words)
end

function Mod.Save()
	local k = picked()
	local words = st.drafts[k.key]
	if not words then return end
	local bad = unknown(k, words)
	local ok, why = false, bad and W.Lf("nothing fills in %s", bad)
	if not bad then ok, why = put(k, W.Clean(words, 400) ~= W.Clean(default(k), 400) and words or nil) end
	if ok then
		st.drafts[k.key] = nil
		Win.note(W.Lf("Saved: %s.", k.label))
	else
		Win.note(W.Lf("Not saved: %s.", why or W.L["refused"]))
	end
	Win.Refresh()
	return ok
end

function Mod.build(parent)
	local p = CreateFrame("Frame", nil, parent)
	p:SetAllPoints()
	local left = CreateFrame("Frame", nil, p)
	left:SetPoint("TOPLEFT", 4, -2)
	left:SetPoint("BOTTOMLEFT", 4, 2)
	left:SetWidth(262)
	p.list = List.Make(left, {
		{ label = W.L["Message"], w = 172, sort = "order", text = function(r) return r.label end },
		{ label = W.L["Words"], w = 64, sort = "state", text = function(r) return r.state end },
	}, st.sort, { pick = function(r) st.kind = r.key end, changed = function() Win.Refresh() end })

	local x, w = 282, 392
	p.title = text(p, "GameFontNormal")
	p.title:SetPoint("TOPLEFT", x, -6)
	p.when = text(p)
	p.when:SetPoint("TOPLEFT", x, -24)
	p.when:SetWidth(w)
	p.when:SetWordWrap(true)
	p.when:SetJustifyV("TOP")

	local box = CreateFrame("Frame", nil, p, "InsetFrameTemplate")
	box:SetPoint("TOPLEFT", x, -56)
	box:SetSize(w, 82)
	box:EnableMouse(true)
	local e = CreateFrame("EditBox", nil, box)
	p.edit = e
	e:SetMultiLine(true)
	e:SetAutoFocus(false)
	e:SetFontObject(GameFontHighlightSmall)
	e:SetMaxLetters(230)
	e:SetPoint("TOPLEFT", 8, -8)
	e:SetWidth(w - 16)
	e:SetHeight(66)
	box:SetScript("OnMouseDown", function() e:SetFocus() end)
	e:SetScript("OnTextChanged", function(self)
		local k = picked()
		if self.kind ~= k.key then return end
		local now = self:GetText() or ""
		st.drafts[k.key] = now ~= inUse(k) and now or nil
		Win.Dirty()
	end)
	e:SetScript("OnEnterPressed", function(self) self:ClearFocus() W.Safe("message", Mod.Save) end)
	e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)

	p.add = KitMod.dropdown(p, 150, function(root)
		for _, word in ipairs(picked().words) do
			root:CreateButton("{" .. word .. "}  " .. ABOUT[word], function()
				e:SetFocus()
				e:Insert("{" .. word .. "}")
			end)
		end
	end)
	if p.add.SetDefaultText then p.add:SetDefaultText(W.L["Insert a detail"]) end
	p.add:SetPoint("TOPLEFT", box, "BOTTOMLEFT", 0, -6)
	p.count = text(p, nil, "RIGHT")
	p.count:SetPoint("TOPRIGHT", box, "BOTTOMRIGHT", -4, -12)

	p.head = text(p, "GameFontNormalSmall")
	p.head:SetPoint("TOPLEFT", x, -180)
	p.head:SetText(W.L["How the other player reads it"])
	p.read = text(p)
	p.read:SetPoint("TOPLEFT", x, -196)
	p.read:SetWidth(w)
	p.read:SetWordWrap(true)
	p.read:SetJustifyV("TOP")
	p.auto = KitMod.check(p, W.L["Send this one by itself"], W.L["Only in the situation described above, never in combat, and with a limit on how many go out."], function(on)
		local k = picked()
		if k.auto then k.auto.set(on) end
		Win.Refresh()
	end)
	p.auto:SetPoint("TOPLEFT", p.read, "BOTTOMLEFT", -4, -10)

	p.save = KitMod.button(p, W.L["Save"], 90, Mod.Save)
	p.undo = KitMod.button(p, W.L["Undo"], 90, function()
		st.drafts[picked().key] = nil
		e.kind = nil
		Win.Refresh()
	end)
	p.reset = KitMod.button(p, W.L["Use Default"], 110, function()
		local k = picked()
		local ok, why = put(k, nil)
		st.drafts[k.key], e.kind = nil, nil
		Win.note(ok and W.L["Back to the default words."] or W.Lf("Not saved: %s.", why or W.L["refused"]))
		Win.Refresh()
	end)
	Win.Bar({ p.save, p.undo, p.reset })
	return p
end

function Mod.draw(p)
	local k, rows = picked()
	for _, r in ipairs(rows) do r.state = st.drafts[r.key] and W.L["Not saved"] or own(r) and W.L["Yours"] or W.L["Default"] end
	local shownRows = {}
	-- (a Mage's own section stands above the long one)
	for _, i in ipairs(Eats.IsMage() and { 1, 3, 2 } or { 1, 2, 3 }) do
		local s = SECTIONS[i]
		local part = {}
		for _, r in ipairs(rows) do if r.section == s[1] then part[#part + 1] = r end end
		shownRows[#shownRows + 1] = { head = true, key = "head " .. s[1], label = s[2], state = "" }
		for _, r in ipairs(List.Sort(part, st.sort)) do shownRows[#shownRows + 1] = r end
	end
	p.list.Set(shownRows, k.key, "")
	local e, draft = p.edit, st.drafts[k.key]
	local words = draft or inUse(k)
	-- (the box is filled for another message, or when its words changed elsewhere; never while somebody types in it)
	if e.kind ~= k.key or (not draft and not e:HasFocus() and e:GetText() ~= words) then
		e.kind = nil
		e:SetText(words)
		e.kind = k.key
	end
	p.title:SetText(k.label)
	p.when:SetText(k.when)
	local shown = words:find("%S") and words or default(k)
	local read = preview(k, shown)
	local max = k.key == "advert" and DR.ADVERT_MAX or k.ours and k.ours_max or DR.TEXT_MAX
	p.read:SetText(read)
	p.count:SetText(#read .. " / " .. max)
	if #read > max then p.count:SetTextColor(1, 0.3, 0.3) else p.count:SetTextColor(0.7, 0.7, 0.7) end
	p.auto:SetShown(k.auto ~= nil)
	if k.auto then p.auto:SetChecked(k.auto.get()) end
	p.save:SetEnabled(draft ~= nil)
	p.undo:SetEnabled(draft ~= nil)
	p.reset:SetEnabled(draft ~= nil or own(k) ~= nil)
	return draft and W.L["Press Enter or click Save to keep your words."] or W.L["Words in {braces} are filled in for you."]
end
