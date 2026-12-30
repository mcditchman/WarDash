-- The world the demo's files run in: a copy of a few harmless game functions and nothing else. What is not in it does not exist for them:
-- no chat, addon messages, channels, invites, trades, macros or saved settings. tools/demo/build.py puts every other file into it.
local _, W = ...
local E = { WarDashDB = {} } -- (forgotten at every /reload)
E._G = E
for name in ([[
	assert date debugprofilestop debugstack error geterrorhandler getmetatable ipairs issecretvalue canaccessvalue math next pairs pcall rawget rawset
	select setmetatable string strtrim table time tonumber tostring type unpack debug
	ButtonFrameTemplate_HidePortrait Constants CreateColor CreateFromMixins CreateVector2D Enum GameFontHighlight GameFontHighlightSmall GameTooltip MenuVariants Minimap
	PanelTemplates_DeselectTab PanelTemplates_SelectTab PanelTemplates_SetNumTabs PanelTemplates_SetTab PanelTemplates_TabResize PlaySound SOUNDKIT STANDARD_TEXT_FONT UIParent YES NO UNKNOWN UNKNOWNOBJECT
	GetBuildInfo GetCursorPosition GetGameTime GetItemInfo GetLocale GetServerTime GetTime InCombatLockdown IsShiftKeyDown
	UnitFactionGroup UnitFullName UnitGUID UnitIsUnit UnitName
]]):gmatch("%S+") do E[name] = _G[name] end
E.C_Timer = C_Timer
E.C_Item = type(C_Item) == "table" and { GetItemInfo = C_Item.GetItemInfo } or nil
E.C_ChatInfo = { RegisterAddonMessagePrefix = function() return false end } -- (and no way to send)
E.StaticPopupDialogs, E.SlashCmdList, E.UISpecialFrames = {}, {}, {}
E.StaticPopup_Show = function() end
E.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
E.UIErrorsFrame = { AddMessage = function() end }
E.UnitLevel = function() return 60 end
E.UnitClass = function() if W.demoRole == "mage" then return "Mage", "MAGE", 8 end return "Warlock", "WARLOCK", 9 end

-- Frames get names of their own, are never secure, and hear nothing of the game but logging in and fights.
local HEARS = { ADDON_LOADED = true, PLAYER_LOGIN = true, PLAYER_ENTERING_WORLD = true, PLAYER_REGEN_DISABLED = true, PLAYER_REGEN_ENABLED = true }
local create = CreateFrame
E.CreateFrame = function(kind, name, parent, template)
	name = name and "WarDashDemo" .. name:gsub("^WarDash", "") or nil
	if template and template:find("Secure") then template = nil end
	local f = create(kind, name, parent, template)
	if not template then
		local hear = f.RegisterEvent
		f.RegisterEvent = function(self, event) if HEARS[event] then return hear(self, event) end end
		f.RegisterUnitEvent = function() end
		f.RegisterAllEvents = function() end
	end
	return f
end
W.ENV = E

UISpecialFrames[#UISpecialFrames + 1] = "WarDashDemoFrame"
SLASH_WARDASHDEMO1 = "/wddemo"
SlashCmdList.WARDASHDEMO = function() W.DemoPanel() end
W.DemoSay = function(line) DEFAULT_CHAT_FRAME:AddMessage("|cffffd100WarDash Demo:|r " .. line) end
