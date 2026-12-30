-- The settings saved under the old name (Wayfare) are taken over once. usage: lua5.1 tools/test_rename.lua
local G = dofile((arg[1] or ".") .. "/tools/game.lua")
local W, check = G.W, G.check
WayfareDB = { favs = { ["old pal"] = true }, favMages = { ["some mage"] = true }, showBusy = true, minimapAngle = 77 }
W.InitDB()
check("favourites carried over", W.db.favs["old pal"] == true and W.db.favMages["some mage"] == true)
check("settings carried over", tostring(W.db.showBusy) .. " " .. W.db.minimapAngle, "true 77")
check("saved under the new name", WarDashDB == W.db)
WarDashDB, WayfareDB = { minimapAngle = 5 }, { minimapAngle = 77 }
W.InitDB()
check("only once", W.db.minimapAngle, 5)
WarDashDB, WayfareDB = nil, nil
W.InitDB()
check("a new player starts fresh", next(W.db.favs) == nil)
print(G.failures() == 0 and "all passed" or G.failures() .. " failed")
os.exit(G.failures() == 0 and 0 or 1)
