-- usage: lua5.1 tools/demo/test.lua <built WarDashDemo folder>
-- Clicks through every picture and proves that the demo reaches none of the game's senders, saves nothing and leaves no globals.
if not setfenv then
	setfenv = function(level, env)
		local fn = debug.getinfo(level + 1, "f").func
		for i = 1, 255 do
			local n = debug.getupvalue(fn, i)
			if n == "_ENV" then debug.upvaluejoin(fn, i, function() return env end, 1) return fn end
			if not n then error("no _ENV") end
		end
	end
end
ADDON = "WarDashDemo"
local touched = {}
local function trap(name) return function() touched[#touched + 1] = name end end
local real = dofile
local G
do
	-- the traps are laid when the addon's first file is loaded, after the stand-in game has made its own functions
	local load0 = loadfile
	loadfile = function(path)
		if path:find("Seal.lua", 1, true) then
			for _, n in ipairs({ "SendChatMessage", "AcceptGroup", "DeclineGroup", "InviteUnit", "LeaveParty", "InitiateTrade", "AcceptTrade", "SetTradeMoney", "JoinTemporaryChannel", "JoinChannelByName",
				"LeaveChannelByName", "ConfirmSummon", "TakeTaxiNode", "ReloadUI", "DisableAddOn", "StaticPopup_Show", "hooksecurefunc", "ChatFrame_AddMessageEventFilter", "SetOverrideBindingClick" }) do _G[n] = trap(n) end
			for _, t in ipairs({ "C_ChatInfo", "C_PartyInfo", "C_Club", "C_LFGList", "C_SummonInfo", "C_AddOns", "C_FriendList" }) do
				_G[t] = setmetatable({}, { __index = function(_, k) return trap(t .. "." .. k) end })
			end
			WarDashDB = setmetatable({}, { __index = function(_, k) touched[#touched + 1] = "read WarDashDB." .. tostring(k) end, __newindex = function(_, k) touched[#touched + 1] = "write WarDashDB." .. tostring(k) end })
			SlashCmdList = SlashCmdList or {}
			UISpecialFrames = UISpecialFrames or {}
			if os.getenv("SIDE") == "Horde" then UnitFactionGroup = function() return "Horde", "Horde" end end
			before = {} for k in pairs(_G) do before[k] = true end
		end
		return load0(path)
	end
end
arg[2] = "WarDashDemo.toc"
G = real("tools/game.lua")
local W, check, run = G.W, G.check, G.run
local said = {}
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) said[#said + 1] = t end }
G.event("ADDON_LOADED", "WarDashDemo") G.event("PLAYER_LOGIN") G.event("PLAYER_ENTERING_WORLD", true, false)
run(5)
local Win, Ride = W.Mod("UI.Window"), W.Mod("UI.Ride")
check("the panel is there, and says what it is", W.demoPanel ~= nil and W.demoPanel:IsShown() and #said, 1)
Win.Show("services") run(3)
for i in ipairs(Win.frame.tabs) do local s = Win.frame.pages[i] and Win.frame.pages[i]:IsShown() and Win.frame.pages[i].sell if s then check("opened by its tab, the first rider is picked", s.drop:IsEnabled() and s.list.selected == s.list.data[1].key) check("the status menu", s.open._default:find("Open", 1, true) ~= nil and #s.open:Open(), 3) end end
Win.Toggle(false)
local function shot(i) W.demoPanel.buttons[i]:Click() run(0.5) end
local function pic(name, f) if PICTURE then PICTURE(name, f) end end
local function page() for i in ipairs(Win.frame.tabs) do if Win.frame.pages[i]:IsShown() then return Win.frame.pages[i] end end end
local function status() return tostring(Win.frame.status:GetText()):gsub("|T.-|t", "") end

shot(1) pic("travel", Win.frame)
check("Travel is full", #page().list.data, 17) print("     " .. status())
check("favourites on top", page().list.data[1].fav and page().list.data[2].fav and page().list.data[3].fav) pic("menu", page().where:Open() and page().where:Open().frame)
run(400) check("and stays so", #page().list.data, 17)
page().action:Click() run(0.5)
check("Request starts a made-up trip", Ride.IsShown() and not Win.IsShown())
shot(2) check("food: a Mage and a basket", page().basket:IsShown() and page().total:GetText(), "4 of 6 stacks") pic("provisions", Win.frame) print("     " .. status())
page().order:Click() run(0.5) print("     " .. status()) page().order:Click() run(1.5)
local seen = {}
W.CancelRide()
for i = 1, 14 do
	shot(3)
	local v = Ride.View()
	seen[i] = v and v.kind .. v.cur or "-"
	print(("     %d %s | %s"):format(i, v and v.line or tostring(v and v.steps[v.cur]), v and tostring(v.say) or "")) pic("trip" .. i, Ride.frame)
	run(1)
end
check("every step of a summon and of a portal", table.concat(seen, " "), "ride2 ride3 ride3 ride3 ride4 ride4 ride5 ride6 ride2 portal2 portal3 portal4 portal5 portal6")
W.demoPanel.buttons[3]:Click() run(200) check("a trip waits for its picture", Ride.IsShown() and Ride.View().cur, 2)
for i, what in ipairs({ "sell", "mage", "portals" }) do
	shot(4) check("My Services: " .. what, page()[what]:IsShown()) pic("services" .. i, Win.frame) check("     with rows", #page()[what].list.data > 2) print("     " .. status())
	run(60) check("     still", #page()[what].list.data > 2)
	page()[what].where:Open() W.demoPanel:Show()
	local b = _G["WarDashDemo" .. ({ "AdvertButton", "FoodAdvertButton", "PortalAdvertButton" })[i]]
	b:Run("PreClick", "LeftButton", false) check("     an advert posts nothing", (b._attr.macrotext or ""), "") b:Run("PostClick", "LeftButton", false) print("     " .. status())
end
shot(5) check("History", #page().list.data, 15) pic("history", Win.frame) print("     " .. status())
shot(6) check("Settings", page().options:IsShown()) pic("settings", Win.frame)
page().toMessages:Click() run(0.5) check("Messages", page().messages:IsShown()) pic("messages", Win.frame)
-- a rider can be picked, marked as paid and removed
shot(4) if not page().sell:IsShown() then shot(4) end if not page().sell:IsShown() then shot(4) end
local sell = page().sell
sell.list.rows[2]:Click() run(1.5)
check("one who isn't summoned yet can't be marked as paid", sell.drop:IsEnabled() and not sell.paid:IsEnabled())
sell.list.rows[1]:Click() run(60)
check("a rider can be picked", sell.list.selected == sell.list.data[1].key and sell.paid:IsEnabled() and sell.drop:IsEnabled() and sell.invite:IsEnabled()) pic("picked", Win.frame)
sell.paid:Click() run(0.5) check("marked as paid", sell.list.data[1].due == 0 and not sell.paid:IsEnabled())
sell.drop:Click() run(0.5) check("and removed", #sell.list.data, 3)
-- press everything there is
for round = 1, 3 do
	for i = 1, #G.all do
		local o = G.all[i]
		if o._kind == "Button" and o:IsVisible() and o._enabled ~= false and o._scripts and o._scripts.OnClick then o:Click() end
	end
	run(3) shot(4)
end
G.event("PLAYER_REGEN_DISABLED") G.fight(true) run(1) shot(1) shot(3) G.fight(false) G.event("PLAYER_REGEN_ENABLED") run(2)
G.event("PLAYER_LOGOUT") run(1)
check("nothing was sent, joined, invited, traded or saved", table.concat(touched, ", "), "")
local new = {}
for k in pairs(_G) do if not before[k] and k ~= "before" and k ~= "arg" then new[#new + 1] = tostring(k) end end
table.sort(new)
check("the only new globals are its own", table.concat(new, " "):gsub("WarDashDemo%w*", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""), "SLASH_WARDASHDEMO1")
if W.lastError then print("lastError: " .. tostring(W.lastError)) end
print(G.failures() == 0 and "all passed" or G.failures() .. " failed")
os.exit(G.failures() == 0 and 0 or 1)
