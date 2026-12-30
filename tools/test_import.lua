-- The one-time copy of Wuber progress. usage: lua5.1 tools/test_import.lua
local W, login, popped = {}, nil, nil
W.OnLogin = function(f) login = f end
W.L = setmetatable({}, { __index = function(_, k) return k end })
StaticPopupDialogs = {}
StaticPopup_Show = function(name) popped = name end
assert(loadfile("Core/Import.lua"))("WarDash", W)

local function fresh() return { milestones = {}, totals = { rides = 0 }, rides = {}, flights = {}, favs = {}, drive = { stats = { rides = 0 } } } end
local bad = 0
local function check(name, ok) print((ok and "ok   " or "FAIL ") .. name) if not ok then bad = bad + 1 end end

-- no Wuber: nothing happens
W.db, WuberDB, popped = fresh(), nil, nil
login()
check("without Wuber nothing is imported", not W.db.importedWuber)

W.db = fresh()
W.db.milestones.rides5 = 50
W.db.favs["wyft pal"] = true
WuberDB = { milestones = { first = 10, rides5 = 20 }, totals = { rides = 26 }, rides = { "a", "b" }, flights = { "f" },
	favs = { ["old pal"] = true }, tierSeen = 3, drive = { stats = { rides = 4 } } }
login()
check("achievements copied, earliest date kept", W.db.milestones.first == 10 and W.db.milestones.rides5 == 20)
check("ride history copied", W.db.totals.rides == 26 and #W.db.rides == 2 and #W.db.flights == 1)
check("favourites merged", W.db.favs["wyft pal"] and W.db.favs["old pal"])
check("driver stats and level copied", W.db.drive.stats.rides == 4 and W.db.tierSeen == 3)
check("shows no popup", popped == nil)
W.db.totals.rides = 99
login()
check("imports once", W.db.totals.rides == 99)

-- more rides in Wyft than in Wuber: Wyft's history stays
W.db = fresh()
W.db.totals.rides, W.db.rides = 30, { "mine" }
login()
check("never replaces a longer history", W.db.totals.rides == 30 and W.db.rides[1] == "mine")
os.exit(bad == 0 and 0 or 1)
