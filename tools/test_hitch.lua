-- A buyer with WarDash and sellers who run the real Hitchhiker: they are listed, asked by whisper, and a portal, a summon and a food
-- order go from the request to the payment. Nothing of ours may be written in Hitchhiker's channel.
-- usage: lua5.1 tools/test_hitch.lua [addonDir] <folder of the real Hitchhiker, with its .toc without Libs and UI as Core.toc>
local dir, hitch = arg[1] or ".", arg[2]
local T = assert(loadfile(dir .. "/tools/players.lua"))(dir)
local check, gone, player, run, trade, press, wire, groups = T.check, T.gone, T.player, T.run, T.trade, T.press, T.wire, T.groups

-- the world: every zone 5000 yards wide on its continent
local ORIGIN = { [1446] = { 1, 0, 0 }, [1413] = { 1, 0, 9000 }, [1453] = { 0, 0, 0 }, [1455] = { 0, 0, 6000 } }
local function vector(x, y) return { x = x, y = y, GetXY = function(v) return v.x, v.y end } end
local function geography(p)
	local e = p.env
	p.pos = { 0.5, 0.5 }
	local function who(unit)
		if unit == "player" then return p end
		return T.players[e.UnitName(unit) or ""]
	end
	e.CreateVector2D = vector
	e.C_Map = {
		GetBestMapForUnit = function(u) local q = who(u) return q and q.zone[3] end,
		GetPlayerMapPosition = function(_, u) local q = who(u) return q and vector(q.pos[1], q.pos[2]) end,
		GetWorldPosFromMapPos = function(map, v) local o = ORIGIN[map] if o then return o[1], vector(o[2] + v.x * 5000, o[3] + v.y * 5000) end end,
		GetMapInfo = function(map) return ({ [1446] = { name = "Tanaris", mapType = 3 }, [1453] = { name = "Stormwind City", mapType = 3 }, [1413] = { name = "The Barrens", mapType = 3 } })[map] end,
	}
	e.UnitLevel = function() return 60 end
	e.UnitFactionGroup = function() return "Alliance" end
	e.C_SpellBook = { IsSpellKnown = function(id) return p.spells[id] == true end }
	e.C_Item.GetItemCount = function() return 20 end -- (runes and shards)
	p.echo = true
	local from = os.time()
	e.GetServerTime = function() return from + math.floor(p.G.now()) end -- (runs with the test's own clock)
end
local rita = player("Rita Red", "WARRIOR", dir, "WarDash.toc")
local moss = player("Moss Gate", "MAGE", hitch, "Core.toc", "Hitchhiker")
local lou = player("Lou Lock", "WARLOCK", hitch, "Core.toc", "Hitchhiker")
for _, p in ipairs({ rita, moss, lou }) do geography(p) end
rita.zone, moss.zone, lou.zone = { "The Barrens", "", 1413 }, { "The Barrens", "Ratchet", 1413 }, { "Tanaris", "Gadgetzan", 1446 }
rita.pos, moss.pos = { 0.3, 0.3 }, { 0.6, 0.4 }
moss.spells[10059], moss.spells[11416], moss.spells[10140], moss.spells[10145], lou.spells[698] = true, true, true, true, true
rita.W.SetRuleset("EU-PvP")
rita.W.Eats.probe = { state = "on" }
rita.W.Eats.MinLevel = function(id) return ({ 1, 5, 15, 25, 35, 45, 55 })[rita.W.Eats.RankOf(id)] end
rita.W.Eats.MyLevel = function() return 60 end
local function duty(p, set) local s = p.W.HH.db.settings for k, v in pairs(set) do s[k] = v end p.W.HH.UpdateDuty() end
duty(moss, { driving = true, offerRide = false, offerPortal = true, portalPrice = 6000, offerFood = true, foodPrice = 800, offerSummon = false })
duty(lou, { driving = true, offerRide = false, offerSummon = true, summonPrice = 2000, offerPortal = false, offerFood = false })
run(5)
check("their channel is not held before the window is open", rita.env.GetChannelName("HitchhikerRides"), 0)

local H, Travel, Win, Small = rita.W.Hitch, rita.W.Mod("UI.Travel"), rita.W.Mod("UI.Window"), rita.W.Mod("UI.Ride")
Win.Show("travel") run(200)
check("it is while she looks, after WarDash's own", rita.env.GetChannelName("HitchhikerRides") > rita.env.GetChannelName("WarDashRideA"))
local rows = Travel.Rows(nil, false, { key = "price" })
local function list() local t = {} for _, r in ipairs(rows) do t[#t + 1] = r.kind .. " " .. r.dest .. " " .. r.price .. " " .. r.status end return table.concat(t, ", ") end
check("their portals and summon are listed, the summon at their lowest fare", list(), "Summon Gadgetzan 3000 0 of 2 clickers, Portal Ironforge 6000 Comes to you, Portal Stormwind 6000 Comes to you")
local function page() local f = Win.frame for i in ipairs(f.tabs) do if f.pages[i]:IsShown() then return f.pages[i], f end end end
local function status() return select(2, page()).status:GetText():gsub("\n", " / ") end
local function step() local v = Small.View() return v.cur .. " " .. Small.frame.steps[math.min(v.cur, 5)].text:GetText():gsub("|T.-|t", "") end
local function pick(service, code, key) Travel.Select("hitch:" .. service .. ":" .. code .. ":" .. key) run(1) end
local function theirs(p) return p.W.HH.Ride() end
local function request(p) for id, r in pairs(p.W.HH.state.open) do return id, r end end

---------------------------------------------------------------------------
-- A portal: the Mage comes
---------------------------------------------------------------------------
pick("portal", "s", "moss gate")
check("the button says so", page().action:GetText(), "Request Portal") print("     " .. status())
check("a click types no whisper in chat", press(rita, "WarDashRequestButton"), "")
check("the small window follows it", step(), "2 Waiting for an answer") run(3)
local id, req = request(moss)
check("Moss sees the request", req and req.sender .. " " .. req.service .. " " .. req.fare .. " " .. req.to.text, "Rita-Red portal 6000 Stormwind")
check("and can take it", req and moss.W.HH.Visible(req) == true)
gone("Lou does not hear of it", request(lou))
moss.W.HH.Offer(id) run(3)
check("agreed on both sides", H.Mine().state .. " " .. theirs(moss).state, "accepted assigned") print("     " .. Travel.HitchText())
check("step: the invite", step(), "3 Accept the group invite")
moss.env.C_PartyInfo.InviteUnit(theirs(moss).partner) run(3)
check("her invite is accepted", rita.W.InGroupWith("moss gate"))
check("step: she is coming", step():match("^4 On the way") ~= nil) print("     " .. step() .. " / " .. Travel.HitchText())
moss.zone, moss.pos = { "The Barrens", "", 1413 }, { 0.3, 0.301 } run(4)
check("she is here", H.Mine().here == true and step():match("^4 Pay ") ~= nil) print("     " .. Travel.HitchText())
trade(rita, moss, 6000) run(2)
check("paid on both sides", H.Mine().full == true and theirs(moss).paid, 6000)
moss.W.Cast.Handlers.UNIT_SPELLCAST_START("player", "c1", 10059) run(1)
moss.W.Cast.Handlers.UNIT_SPELLCAST_SUCCEEDED("player", "c1", 10059) run(2)
check("step: click it", step(), "5 Click the portal now")
rita.zone, rita.pos = { "Stormwind City", "Trade District", 1453 }, { 0.5, 0.5 } rita.G.event("ZONE_CHANGED_NEW_AREA") run(4)
check("arrived", H.Mine().state, "done")
gone("Moss is told and has finished too", theirs(moss)) run(8)
gone("Rita left the group", groups["Rita Red"])
local deal = rita.W.Deals()[1]
check("in History", deal and deal.kind .. " " .. deal.who .. " " .. deal.dest .. " " .. deal.paid, "portal Moss Gate Stormwind 6000")

---------------------------------------------------------------------------
-- A summon
---------------------------------------------------------------------------
rita.zone, rita.pos = { "The Barrens", "", 1413 }, { 0.3, 0.3 } moss.pos = { 0.6, 0.4 } run(35)
Win.Show("travel") pick("summon", "-", "lou lock")
press(rita, "WarDashRequestButton") run(3)
id, req = request(lou)
check("Lou sees the request", req and lou.W.HH.Visible(req) == true and req.service .. " " .. req.fare, "summon 3000")
lou.W.HH.Offer(id) run(3)
lou.env.C_PartyInfo.InviteUnit(theirs(lou).partner) run(3)
check("step: wait for it", step(), "4 Wait for your summon")
lou.W.Cast.Handlers.UNIT_SPELLCAST_SUCCEEDED("player", "c2", 698) run(2)
check("step: the spell is cast", step(), "4 You're being summoned")
rita.G.event("CONFIRM_SUMMON") run(2)
check("step: take it", step(), "4 Accept the summon")
rita.zone, rita.pos = { "Tanaris", "Gadgetzan", 1446 }, { 0.51, 0.5 } rita.G.event("ZONE_CHANGED_NEW_AREA") run(4)
check("landed: pay now", H.Live() and step():match("^5 Pay ") ~= nil and Small.frame.action:GetText(), "I Have Paid") print("     " .. Travel.HitchText())
check("Lou knows", theirs(lou) and theirs(lou).state, "dropped")
trade(rita, lou, 3000) run(3)
check("paid: done on both sides", H.Mine().state .. tostring(theirs(lou)), "donenil")
rita.W.Mod("UI.History").state.kind = nil
local hist = rita.W.Mod("UI.History").Rows("bought", "summon")
check("a summon in History, and in its total", #hist .. " " .. hist[1].spent .. " " .. select(2, rita.W.Mod("UI.History").Totals("summon")), "1 3000 3000")
rita.leave() run(35)

---------------------------------------------------------------------------
-- Food and water
---------------------------------------------------------------------------
rita.zone, rita.pos = { "The Barrens", "", 1413 }, { 0.3, 0.3 } run(2)
Win.Show("provisions") run(1)
local pr = page()
check("Moss brings food", #pr.list.data == 1 and pr.list.data[1].key .. " " .. pr.list.data[1].fee .. " " .. pr.list.data[1].water, "moss gate 800 Made to order")
pr.list.rows[1]:Click() run(1)
pr.kinds.water.more:Click() pr.kinds.water.more:Click() pr.kinds.food.more:Click() run(1) print("     " .. status())
pr.order:Click() run(3)
id, req = request(moss)
check("Moss sees the order", req and moss.W.HH.Visible(req) == true and req.fare .. " " .. req.order.water .. "+" .. req.order.bread, "2400 2+1")
moss.W.HH.Offer(id) run(3)
check("step: on the way", step():match("^3 On the way") ~= nil) print("     " .. step())
check("no group is needed", groups["Rita Red"] == nil)
trade(rita, moss, 1000) run(2) check("part of it is not all", H.Live() and H.Mine().paid, 1000)
trade(rita, moss, 1400) run(3)
check("paid and delivered", H.Mine().state .. tostring(theirs(moss)), "donenil")
check("in History", rita.W.Deals()[#rita.W.Deals()].kind .. " " .. rita.W.Deals()[#rita.W.Deals()].paid, "food 2400")

---------------------------------------------------------------------------
-- When it doesn't work out
---------------------------------------------------------------------------
run(35) Win.Show("travel")
local function ask() pick("portal", "i", "moss gate") local m, why = H.Request("moss gate", "portal", "i") run(3) return m, why end
ask() id = request(moss) H.Cancel() run(3)
gone("cancelled: gone for Moss", request(moss))
ask() run(100)
check("no answer", H.Mine() == nil or H.Mine().state, H.Mine() and "timeout" or true) gone("and gone for Moss", request(moss))
run(35) ask() id = request(moss) moss.W.HH.Offer(id) run(3) H.Cancel() run(3)
gone("cancelled after the yes: Moss is told", theirs(moss))
run(1) ask() id = request(moss) moss.W.HH.Offer(id) run(3) moss.W.HH.Cancel() run(3)
check("Moss calls it off", H.Mine().state, "declined") print("     " .. Travel.HitchText())
ask() check("one trip at a time", select(2, H.Request("lou lock", "summon")), "active")
check("nor a portal of WarDash's own", rita.W.Portals.Block("x", "s"), "gone") H.Cancel()
rita.env.C_Map.GetPlayerMapPosition = function() end
check("no position, no request", select(2, H.Request("moss gate", "portal", "i")), "where") geography(rita) rita.pos = { 0.3, 0.3 }

-- strangers and nonsense
local function fake(text, how, from, chan) rita.G.event("CHAT_MSG_ADDON", "Hitchhiker", text, how, from, "Rita Red", 0, chan and 5 or 0, chan or "") end
local m = ask()
fake("5~O~" .. m.id .. "~A~60~5~0~0~0~", "WHISPER", "Mallory Mean") fake("5~O~" .. m.id .. "~A~60~5~0~0~0~", "CHANNEL", "Moss Gate", "HitchhikerRides")
check("only the asked seller can say yes, and only by whisper", H.Mine().state, "asking") H.Cancel()
for _, t in ipairs({ "", "5", "5~H", "5~H~0", "4~H~0~P~A~60~0~0~1~1~1~abc~77~0~1413~1~1~x", "5~H~0~PSF~H~60~0~0~1~1~1~abc~77~0~1413~1~1~x", "5~S~~~", "5~X~", "5~N~0~a,b,c", "5~B~x~Rita-Red~1~9" }) do fake(t, "CHANNEL", "Mallory Mean", "HitchhikerRides") fake(t, "WHISPER", "Mallory Mean") end
gone("a stranger's nonsense and the other faction list nothing", H.Sellers()["mallory mean"])

-- with Hitchhiker itself installed, the channel is that addon's: neither joined, left nor hidden by us
local before = rita.env.C_AddOns.IsAddOnLoaded
rita.env.C_AddOns.IsAddOnLoaded = function(n) return n == "Hitchhiker" end
Win.Toggle(false) run(200)
check("Hitchhiker installed as well: its channel stays", rita.env.GetChannelName("HitchhikerRides") > 0)
gone("and is not taken for ours", rita.W.Mod("Net.Own").isName("HitchhikerRides") or nil)
rita.env.C_AddOns.IsAddOnLoaded = before
Win.Show("travel") run(130)

-- off duty, off
duty(lou, { driving = false }) run(130)
gone("off duty: gone", H.Sellers()["lou lock"])
rita.W.Mod("UI.Settings") H.SetOn(false) run(3)
check("switched off: no rows, their channel is left", #H.Rows() .. " " .. rita.env.GetChannelName("HitchhikerRides"), "0 0")
H.SetOn(true) run(25)
check("switched on again: the ones met are asked, not waited for", H.Sellers()["moss gate"] ~= nil)
Win.Toggle(false) run(200)
check("closed: their channel is left", rita.env.GetChannelName("HitchhikerRides"), 0)

local loud, kinds = 0, {}
for _, w in ipairs(wire) do
	if w.from == "Rita Red" and w.prefix == "Hitchhiker" then
		if w.how ~= "WHISPER" then loud = loud + 1 end
		kinds[w.text:match("^5~(%u)~") or "?"] = true
	end
end
check("nothing of ours in their channel", loud, 0)
local k = {} for x in pairs(kinds) do k[#k + 1] = x end table.sort(k) print("     whispered: " .. table.concat(k, " "))
check("no error", rita.G.failures(), 0)
if rita.W.lastError then print("     lastError: " .. tostring(rita.W.lastError)) end
print(T.failed() == 0 and "all passed" or T.failed() .. " failed")
os.exit(T.failed() == 0 and 0 or 1)
