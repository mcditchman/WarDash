-- Module: UI.Secure
-- Purpose: Asking a Warlock for a summon and cancelling it (the checks and the whisper), and the secure buttons that do what the game
--   allows only from a real click: a whisper, a line in public chat, a target.
-- API: Mod.requestBlock, BLOCK_TEXT, cardFare, requestMacro, cancelMacro, doCancel; Mod.Cover(plain, plan, act, wanted)
-- From: UI/Secure.lua of Wuber and Wyft (the checks and macros); Mod.Cover new in WarDash
--
local _, W = ...
local Mod = W.Module("UI.Secure", { "UI.Kit" })
local KitMod = W.Mod("UI.Kit")
local UI = W.UI
local S, N, call, macroSafe = KitMod.S, KitMod.N, KitMod.call, KitMod.macroSafe
local cancellable, rideActive, onNetwork = KitMod.cancellable, KitMod.rideActive, KitMod.onNetwork
local function money(c) return W.Money(c or 0) end
local function myKey() return W.myKey or W.Key(call(W.UnitName, "player")) end
local function inGroup() return call(W.InGroup) == true end
local function inGroupWith(key) return call(W.InGroupWith, key) == true end

local function requestBlock(key)
	local d = UI.Driver(key)
	if not d then return "gone" end
	if d.key == myKey() then return "self" end
	if d.state == "paused" then return "paused" end
	if rideActive() then return "active" end
	if type(W.AlreadyAt) == "function" and call(W.AlreadyAt, d.dest, d) then return "here", d end
	if inGroup() and not inGroupWith(d.key) then return "group" end
	if not onNetwork() and not (W.drivers and W.drivers[d.key]) then return "offline" end
	return nil, d
end

local BLOCK_TEXT = W.LWords(function() return {
	gone = W.L["That driver has gone offline"],
	self = W.L["That's you!"],
	paused = W.L["That driver has paused for now"],
	active = W.L["You already have a ride under way"],
	group = W.L["Leave your group first"],
	offline = W.L["The network is unavailable"],
	here = W.L["You're already there"],
} end)

local function cardFare(d)
	if type(W.GuildRideWith) == "function" and call(W.GuildRideWith, d) == true then return 0 end -- on the house: no fare shown
	return N(d.price) or 0
end

-- "/w Name-Surname text" checked: one line, a plain name, at most 255 bytes.
local function checkMacro(macro)
	macro = S(macro)
	if not macro or macro:find("[\r\n|]") then return nil end
	local target, line = macro:match("^/w (%S+) (.+)$")
	if not target or target:find("/", 1, true) then return nil end
	line = macroSafe(line, 200)
	if not line then return nil end
	local out = "/w " .. target .. " " .. line
	if #out > 255 then return nil end
	return out, line
end

local function requestMacro(key, d)
	local macro
	if type(W.RequestMacro) == "function" then
		macro = call(W.RequestMacro, key)
	elseif type(W.RequestWhisper) == "function" then
		local line, target = call(W.RequestWhisper, key)
		if line and target then macro = "/w " .. tostring(target) .. " " .. tostring(line) end
	elseif d then
		local target = W.Tell and call(W.Tell, d.name) or (d.name:gsub("%s+", "-"))
		macro = "/w " .. tostring(target) .. " WTB summon to " .. d.dest .. " for " .. money(d.price)
	end
	return checkMacro(macro)
end

local CANCEL_LINE = "Sorry, I have to cancel - thanks anyway"

local function cancelMacro(rv)
	local macro
	if type(W.CancelMacro) == "function" then macro = call(W.CancelMacro) end
	local ok, line = checkMacro(macro)
	if not ok and rv and rv.driver then
		local target = W.Tell and call(W.Tell, rv.driver) or rv.driver:gsub("%s+", "-")
		ok, line = checkMacro("/w " .. tostring(target) .. " " .. CANCEL_LINE)
	end
	if not ok then return nil end
	-- the line must never read as a new request
	if line:lower():find("summon", 1, true) then
		ok = checkMacro((ok:match("^(/w %S+ )") or "") .. CANCEL_LINE)
	end
	return ok
end

-- Cancels the ride (or the booking that still looks for a Warlock). whispered: the secure button has told the Warlock in chat.
local function doCancel(whispered)
	local rv = UI.Ride()
	local bs = type(W.Booking) == "table" and W.Booking.ON == true and call(W.Booking.State) or nil
	if type(bs) == "table" and bs.active then
		call(W.Booking.Cancel)
	elseif not cancellable(rv) or call(W.CancelRide) == false then
		return UI.Toast(W.L["Too late to cancel now"], "warn")
	end
	call(W.ClearRide)
	UI.Toast((whispered or not W.InCombat()) and W.L["Ride cancelled"] or W.L["Ride cancelled. No whisper in combat."], "info")
end

---------------------------------------------------------------------------
-- A secure button over a plain one. It belongs to the screen, not to the window, and lies there only out of combat, so the window
-- is never protected. In combat the plain button under it takes the click.
---------------------------------------------------------------------------

local covers = {}

-- plan() -> { macro = text or nil, ... } for this click, or nil. act(plan, whispered) runs after the macro. wanted(): it may lie there now.
function Mod.Cover(name, plain, plan, act, wanted)
	local c = { plain = plain, wanted = wanted, name = name }
	covers[#covers + 1] = c
	function c.Build()
		local b = CreateFrame("Button", name, UIParent, "SecureActionButtonTemplate")
		b:RegisterForClicks("LeftButtonUp")
		b:SetAttribute("useOnKeyDown", false)
		b:SetAttribute("type", "macro")
		b:SetAttribute("macrotext", "")
		b:Hide()
		b:SetScript("PreClick", function(self, _, down)
			self.armed = nil
			if down or W.InCombat() then return end
			self:SetAttribute("macrotext", "")
			W.Safe(name, function()
				local p = plan()
				if not p then return end
				if p.macro then self:SetAttribute("macrotext", p.macro) end
				self.armed = p
			end)
		end)
		b:SetScript("PostClick", function(self, _, down)
			if down then return end
			local p = self.armed
			self.armed = nil
			if not W.InCombat() then self:SetAttribute("macrotext", "") end
			if p then W.Safe(name, act, p, p.macro ~= nil) else W.Fire("SECURE_REFUSED") end
		end)
		b:SetScript("OnEnter", function()
			plain:LockHighlight()
			if plain:GetScript("OnEnter") then plain:GetScript("OnEnter")(plain) end
		end)
		b:SetScript("OnLeave", function()
			plain:UnlockHighlight()
			plain:SetButtonState("NORMAL")
			GameTooltip:Hide()
		end)
		b:SetScript("OnMouseDown", function() plain:SetButtonState("PUSHED") end)
		b:SetScript("OnMouseUp", function() plain:SetButtonState("NORMAL") end)
		c.button = b
		return b
	end
	return c
end

function Mod.SyncCovers()
	if W.InCombat() then return end
	for _, c in ipairs(covers) do
		local p = c.plain
		local on = p:IsVisible() and p:IsEnabled() and (not c.wanted or c.wanted() == true)
		local b = c.button or on and c.Build()
		if b then
			b:ClearAllPoints()
			if on then
				b:SetAllPoints(p)
				b:SetFrameStrata(p:GetFrameStrata())
				b:SetFrameLevel(p:GetFrameLevel() + 5)
			end
			b:SetShown(on and true or false)
		end
	end
end
-- (the last moment before the game locks protected frames)
W.On("PLAYER_REGEN_DISABLED", function()
	if W.InCombat() then return end
	for _, c in ipairs(covers) do
		if c.button then c.button:Hide() c.button:ClearAllPoints() end
	end
end)
W.On("PLAYER_REGEN_ENABLED", function() W.Safe("secure buttons", Mod.SyncCovers) end)

Mod.requestBlock, Mod.BLOCK_TEXT, Mod.cardFare = requestBlock, BLOCK_TEXT, cardFare
Mod.requestMacro, Mod.cancelMacro, Mod.doCancel = requestMacro, cancelMacro, doCancel
