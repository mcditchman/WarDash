-- Module: Core.Messages
-- Purpose: The player's own words for the lines that the summoning engine's templates (Drive.Chat) don't cover: the answer to a public
--   request, the thank-you and the cancel whisper to a Warlock, and the Mage's adverts. Saved in W.db.messages (the thank-you in
--   W.db.thankText, where Net.Rides reads it). Nothing is sent from here.
-- API: W.Messages.KINDS, .Get(kind), .IsOwn(kind), .Set(kind, text) -> true or false, why; .Own(kind, vars) -> the line to send, or nil
--   when the player wrote none (the caller then uses its built-in one); .Fill(text, vars)
--
local _, W = ...
W.Module("Core.Messages", {})
local M = {}
W.Messages = M

-- default: English, as the built-in line reads; max: bytes once filled in
M.KINDS = {
	reply = { default = "I'm in {dest} and can summon you here. Whisper me \"{request}\".", max = 190, words = { "dest", "price", "request" } },
	thankyou = { default = "Thank you, {driver}! o/", max = 190, words = { "driver" } },
	cancel = { default = "Sorry, I have to cancel - thanks anyway", max = 190, words = { "driver" } },
	foodad = { default = "Conjured food & water, up to 6 stacks for {price}. I come to you. Whisper me.", max = 200, words = { "price" } },
	portalad = { default = "Selling portals to {cities}, {price} each. Whisper me.", max = 200, words = { "cities", "price" } },
}

local function store()
	if type(W.db.messages) ~= "table" then W.db.messages = {} end
	return W.db.messages
end

local function saved(kind)
	local t
	if not W.db then return nil end
	if kind == "thankyou" then t = W.db.thankText else t = store()[kind] end
	if type(t) ~= "string" or t == "" then return nil end
	return t
end

function M.IsOwn(kind)
	local t = saved(kind)
	return t ~= nil and t ~= M.KINDS[kind].default and not (kind == "thankyou" and t == W.L["Thank you, {driver}! o/"])
end
function M.Get(kind) return saved(kind) or M.KINDS[kind].default end

function M.Fill(text, vars)
	return (text:gsub("{(%a+)}", function(k) return vars[k] and tostring(vars[k]) or nil end))
end

-- Why these words can't be used, or nil.
local function refused(kind, text)
	local DR = W.Drive
	local plain = text:gsub("{%a+}", " ")
	if DR.TemplateSpam(plain) then return W.L["the spam filter refused it"] end
	if kind == "reply" then
		if not text:find("{request}", 1, true) then return W.L["keep {request} in it: those are the words they whisper back to you"] end
	elseif kind == "cancel" or kind == "thankyou" then
		-- the Warlock's addon reads this whisper: it must not look like somebody who wants a summon, or asks the price
		local what = DR.Classify(M.Fill(text, { driver = "Driver" }))
		if plain:lower():find("summon", 1, true) or what == "request" or what == "price" or not W.ValidateThankText(text) then
			return W.L["the Warlock's addon would read it as a new request"]
		end
	end
end

function M.Set(kind, text)
	local def = M.KINDS[kind]
	if not (def and W.db) then return false, W.L["no such message"] end
	text = W.Clean(text or "", 400):gsub("^[%s/]+", "")
	if text == "" or text == def.default then
		if kind == "thankyou" then W.db.thankText = W.L["Thank you, {driver}! o/"] else store()[kind] = nil end
	else
		local why = refused(kind, text)
		if why then return false, why end
		if #text > def.max then return false, W.Lf("it is %s letters long: whispers are %s at most", #text, def.max) end
		if kind == "thankyou" then W.db.thankText = text else store()[kind] = text end
	end
	W.Fire("SETTINGS", "messages." .. kind)
	return true
end

function M.Own(kind, vars)
	if not M.IsOwn(kind) then return nil end
	local line = W.Clean(M.Fill(saved(kind), vars), 400)
	if line == "" or #line > 255 then return nil end
	return line
end
