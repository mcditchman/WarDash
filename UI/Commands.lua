-- Module: UI.Commands
-- Purpose: /wardash and /wd, the minimap button, and the names in the game's Key Bindings list.
--
local _, W = ...
local Mod = W.Module("UI.Commands", { "UI.Kit", "UI.Window", "UI.Travel", "UI.Ride" })
local Win, Travel, Ride = W.Mod("UI.Window"), W.Mod("UI.Travel"), W.Mod("UI.Ride")

-- /wardash: opens or closes the window. "drive ...": the summoning engine's typed commands. A place filters Travel.
local function run(msg)
	msg = strtrim(W.Str(msg) or "")
	if msg == "" then return Win.Toggle() end
	local cmd, rest = msg:match("^(%S+)%s*(.*)$")
	cmd = cmd:lower()
	if cmd == "drive" then return W.Drive.Command(rest) end
	if cmd == "language" then return W.Locale.Command(rest) end
	if cmd == "settings" or cmd == "help" or cmd == "options" then return Win.Show("settings") end
	local place = W.PlaceFromWords(msg)
	if not place then return Travel.Search(msg) end
	if not W.PlaceUsable(place) then return W.Print(W.Lf("%s belongs to the other faction.", W.PlaceLabel(place.name))) end
	Travel.ShowPlace(place.name)
end
W.SlashCommand = function(msg) W.Safe("/wardash", run, msg) end

SLASH_WARDASH1, SLASH_WARDASH2 = "/wardash", "/wd"
SlashCmdList["WARDASH"] = W.SlashCommand
BINDING_HEADER_WARDASH = "WarDash"
BINDING_NAME_WARDASH_TOGGLE = W.L["Open WarDash"]
_G["BINDING_NAME_CLICK WarDashDriveButton:LeftButton"] = W.L["The big button"]

---------------------------------------------------------------------------
-- The minimap button
---------------------------------------------------------------------------

local b
local function place()
	local a = math.rad(tonumber(W.db.minimapAngle) or 215)
	local r = Minimap:GetWidth() / 2 + 8
	b:ClearAllPoints()
	b:SetPoint("CENTER", Minimap, "CENTER", math.cos(a) * r, math.sin(a) * r)
end
local function build()
	b = CreateFrame("Button", "WarDashMinimapButton", Minimap)
	Mod.minimap = b
	b:SetSize(31, 31)
	b:SetFrameStrata("MEDIUM")
	b:SetFrameLevel(8)
	b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
	local icon = b:CreateTexture(nil, "BACKGROUND")
	icon:SetTexture("Interface\\Icons\\Spell_Shadow_Twilight")
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	icon:SetSize(19, 19)
	icon:SetPoint("TOPLEFT", 6, -5)
	local ring = b:CreateTexture(nil, "OVERLAY")
	ring:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	ring:SetSize(53, 53)
	ring:SetPoint("TOPLEFT")
	b:RegisterForClicks("LeftButtonUp")
	b:RegisterForDrag("LeftButton")
	-- a trip whose small window was closed comes back first
	b:SetScript("OnClick", function()
		W.Safe("minimap", function()
			if Ride.Live() and not Ride.IsShown() and not Win.IsShown() then Ride.Open() else Win.Toggle() end
		end)
	end)
	b:SetScript("OnDragStart", function(self)
		self:SetScript("OnUpdate", function()
			local x, y = GetCursorPosition()
			local s, cx, cy = Minimap:GetEffectiveScale(), Minimap:GetCenter()
			W.db.minimapAngle = math.deg(math.atan2(y / s - cy, x / s - cx))
			place()
		end)
	end)
	b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	W.Mod("UI.Kit").tip(b, "WarDash", W.L["Click: open or close. Drag: move this button."])
	place()
end
local function sync()
	if W.db.minimapHidden then
		if b then b:Hide() end
		return
	end
	if not b then build() end
	b:Show()
end
W.OnLogin(sync)
W.Listen("SETTINGS", function(key) if key == "minimapHidden" then sync() end end)
