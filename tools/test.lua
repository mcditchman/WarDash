-- Loads every file in the toc against a stub WoW API, then checks that drivers rank by price alone.
-- usage: lua5.1 tools/test.lua [addonDir] [tocName]
local dir, toc = arg[1] or ".", arg[2] or "WarDash.toc"
local stub
stub = setmetatable({}, {
	__index = function() return stub end, __call = function() return stub end, __newindex = function() end,
	__concat = function() return "" end, __add = function() return 0 end, __sub = function() return 0 end,
	__mul = function() return 0 end, __div = function() return 0 end, __unm = function() return 0 end,
	__lt = function() return false end, __le = function() return false end, __len = function() return 0 end,
})
local api = { CreateFrame = true, hooksecurefunc = true, C_Timer = true, C_AddOns = true, C_ChatInfo = true, Enum = true }
setmetatable(_G, { __index = function(_, k)
	if api[k] or k:match("^C_") or k == "UIParent" or k == "GameTooltip" then return stub end
end })
unpack = unpack or table.unpack
bit = { band = function() return 0 end, bor = function() return 0 end, bxor = function() return 0 end, lshift = function() return 0 end, rshift = function() return 0 end }
strsplit = function(sep, s) return s end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
GetTime = function() return 1000 end
time, date = os.time, os.date
GetLocale = function() return "enUS" end
tinsert, wipe = table.insert, function(t) for k in pairs(t) do t[k] = nil end return t end
UISpecialFrames, SlashCmdList, StaticPopupDialogs = {}, {}, {}
format, floor, max, min, abs = string.format, math.floor, math.max, math.min, math.abs
strlower, strupper, strfind, strsub, strlen, strmatch, gsub = string.lower, string.upper, string.find, string.sub, string.len, string.match, string.gsub

local W, failed = {}, 0
for line in io.lines(dir .. "/" .. toc) do
	local file = line:gsub("\r", ""):match("^([^#].-%.lua)$")
	if file then
		local chunk, err = loadfile(dir .. "/" .. file:gsub("\\", "/"))
		local ok = chunk ~= nil
		if chunk then ok, err = pcall(chunk, "WarDash", W) end
		if not ok then failed = failed + 1 print("LOAD FAIL " .. file .. ": " .. tostring(err)) end
	end
end
print("load failures: " .. failed)
local problems = W.CheckModules()
print("module problems: " .. #problems)
for _, p in ipairs(problems) do print("  " .. p) end

W.db = { bookMaxGold = 10, favs = {}, hidden = {} }
-- hostile setup: pretend the dearest driver holds a VIG key and we are on the founders' ruleset
W.IsVig = function(k) return W.Key(k) == W.Key("Anita Lift") end
W.OnFounderRuleset = function() return true end
W.myKey = "test rider-1"
local function driver(name, price) return { key = W.Key(name), name = name, price = price, state = "open", queue = 0, ahead = 0, seats = 4, team = 3, dest = "Ratchet" } end
local names = { "Anita Lift", "Cheap Charlie", "Mid Molly", "Farra Way" }
local prices = { 90000, 5000, 40000, 80000 }
W.drivers = {}
for i, n in ipairs(names) do local d = driver(n, prices[i]) d.creator = W.IsCreator(d.key) W.drivers[d.key] = d end
for _, order in ipairs({ "price", "ready", "best", "offer" }) do
	local ok, list = pcall(W.DriverList.Sorted, order)
	if not ok then
		failed = failed + 1 print(order .. " FAIL " .. tostring(list))
	else
		local got = {}
		for i, d in ipairs(list) do got[i] = d.name end
		got = table.concat(got, ", ")
		local good = got == "Cheap Charlie, Mid Molly, Farra Way, Anita Lift"
		if not good then failed = failed + 1 end
		print((good and "ok   " or "FAIL ") .. order .. ": " .. got)
	end
end
-- fares close together: the cheapest is still picked, for every rider
W.drivers = {}
for i, p in ipairs({ 20000, 30000, 25000, 21000 }) do local d = driver("Close Lock" .. i, p) W.drivers[d.key] = d end
local dearer = 0
for r = 1, 40 do
	W.myKey = "test rider-" .. r
	if W.DriverList.Sorted("offer")[1].price ~= 20000 then dearer = dearer + 1 end
end
if dearer > 0 then failed = failed + 1 end
print((dearer == 0 and "ok   " or "FAIL ") .. "close fares: " .. dearer .. " of 40 riders offered a dearer driver")
if W.lastError then print("lastError: " .. tostring(W.lastError)) end
os.exit((failed == 0 and #problems == 0) and 0 or 1)
