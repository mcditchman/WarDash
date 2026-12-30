-- Module: Portals.Hitch
-- Purpose: The sellers of another addon, Hitchhiker (by Jacob Coffee, MIT): their Mages' portals and food, their Warlocks' summons.
--   We listen in its hidden channel and never write there: whoever the player picks, and sellers met lately (are they on duty?), are asked by hidden whisper alone.
--   There a Mage comes to the buyer, for a portal as well. The gold is moved by the players, as everywhere else.
-- API (W.Hitch): On, SetOn, Sellers, Offer, Rows, Cooks, Ask, Block, Request, Cancel, Mine, Live
-- Events: fires HITCH ("list" | "order" | "stranger", name)
-- Wire: prefix "Hitchhiker", "5~<kind>~<id>~<fields>". Read: H (on duty) in the channel or by whisper, N (names), O A S E C P X of the one trip.
--   Whispered: Q (are you on duty?), R (request), G (taken back), A (agreed), D (too late), L (landed), X (called off)
-- Kept: W.db.hitch (false: off), W.db.hitchSeen (sellers to ask again), W.AddDeal (for History). A trip ends with a /reload.
--
local _, W = ...
W.Module("Portals.Hitch", { "Net.Base", "Net.Own", "Net.Rides", "Portals.Portals" })
local Base, Own = W.Mod("Net.Base"), W.Mod("Net.Own")
local now, address = Base.now, Base.address
local P = W.Portals
local H = {}
W.Hitch = H

local PREFIX, VERSION = "Hitchhiker", "5"
local NAMES = { "HitchhikerRides", "HitchhikerRides2", "HitchhikerRides3" }
local KEEP = 300                -- s a seller lives without a word: they speak every 120 s
local IDLE = 180                -- s after the window was last open the channel is left
local SPARE = 2                 -- channels left free for the player and WarDash's own
local ANSWER = 90               -- s a seller has to answer (they never say no: a request they don't want just lies there)
local STALE = 1800              -- s an accepted trip lives without a word from the seller
local OWING = 300               -- s a summon may stay unpaid before it is put away
local OPEN_FOR = 60             -- s the game keeps a portal open
local LANDED = 600              -- yards from the Warlock's place that count as there
local CAST_MIN, STACK_MIN = 3000, 500 -- their lowest fares: a portal or summon, a stack
local LINE_MAX = 4              -- buyers one seller takes at a time
local STACKS_MAX = 6
local ASK_AGAIN, ASK_N, ASK_MAX = 600, 5, 15 -- s between two questions to one seller; sellers asked at once; and in ASK_AGAIN s
local SEEN_FOR, SEEN_MAX = 7 * 86400, 60
local FLOOD = { n = 12, s = 10 }

-- their letter -> our city's code (Portals.Portals) and the city's map
local CITY = { a = { "s", 1453 }, b = { "i", 1455 }, c = { "d", 1457 }, d = { "o", 1454 }, e = { "u", 1458 }, f = { "t", 1456 } }
local LETTER = { portal = "P", summon = "S", food = "F" }

local sellers, mine = {}, nil
local function fire(what, id) W.Fire("HITCH", what, id) end
local function int(v, lo, hi, default)
	v = W.Int(v)
	return v and v >= lo and v <= hi and v or default
end
local function loaded()
	local fn = type(C_AddOns) == "table" and C_AddOns.IsAddOnLoaded or IsAddOnLoaded
	local ok, v = pcall(fn or error, "Hitchhiker")
	return ok and W.Plain(v) == true
end

function H.On() return W.db.hitch ~= false end
function H.SetOn(on)
	W.db.hitch = on == true
	if on then H.Ask() else sellers = {} end
	fire("list")
end
function H.Mine() return mine end
function H.Live() return mine ~= nil and (mine.state == "asking" or mine.state == "accepted") end

---------------------------------------------------------------------------
-- Their channel: held while the player looks, never written to. With Hitchhiker itself running it is that addon's to join and leave.
---------------------------------------------------------------------------

local chan = { n = 1, online = false, nextJoin = 0, fails = 0 }

local function isName(name)
	if loaded() then return false end
	name = tostring(name):lower():gsub("^%d+%.%s*", "")
	for _, n in ipairs(NAMES) do if name == n:lower() then return true end end
	return false
end
Own.AddName(isName)

local function index()
	local ok, id = pcall(GetChannelName, NAMES[chan.n])
	id = ok and W.Num(id) or nil
	return id and id > 0 and id or nil
end
local function room()
	local res, n = { pcall(GetChannelList) }, 0
	for i = 2, res[1] and table.maxn(res) or 0, 3 do if W.Num(res[i]) then n = n + 1 end end
	return n < W.Mod("Net.Channels").limit() - SPARE
end
local function nextName()
	chan.online, chan.fails, chan.nextJoin = false, 0, now() + 5
	if index() then Base.leaveOurs(NAMES[chan.n]) end
	chan.n = chan.n + 1
	if chan.n > #NAMES then chan.n, chan.nextJoin = 1, now() + 600 end
end
local function looking() return H.On() and (W.UI.IsShown() == true or H.Live()) end

local function join()
	if looking() then chan.usedAt = now() end
	if loaded() or W.InCombat() then return end -- (the game blocks joins and leaves in combat)
	if not H.On() or not chan.usedAt or now() - chan.usedAt > IDLE then
		if index() then Base.leaveOurs(NAMES[chan.n]) end
		chan.online = false
		return
	end
	if index() then
		if not chan.online then
			chan.online, chan.fails = true, 0
			W.HideChannel(NAMES[chan.n])
		end
		return
	end
	chan.online = false
	-- WarDash's own channel goes first
	if now() < chan.nextJoin or not Base.joinReady() or not (Own.Online() or Own.Trouble()) or not room() then return end
	local fn = JoinTemporaryChannel or JoinChannelByName
	if type(fn) ~= "function" then return end
	chan.fails, chan.nextJoin = chan.fails + 1, now() + 15
	if chan.fails > 3 then return nextName() end
	pcall(fn, NAMES[chan.n])
end
local REFUSED = { WRONG_PASSWORD = true, BANNED = true, NOT_ALLOWED_IN_CHANNEL = true }
W.On("CHAT_MSG_CHANNEL_NOTICE", function(kind, _, _, chanString, _, _, _, _, base)
	if not REFUSED[W.Str(kind) or ""] or loaded() then return end
	local about = W.Str(base)
	about = about and about ~= "" and about or W.Str(chanString) or ""
	if about:lower():gsub("^%d+%.%s*", "") == NAMES[chan.n]:lower() then W.Safe("hitch channel", nextName) end
end)

---------------------------------------------------------------------------
-- Whispers
---------------------------------------------------------------------------

local function tell(addr, kind, id, ...)
	return Own.Raw(PREFIX, addr, table.concat({ VERSION, kind, id, ... }, "~"), kind .. ":" .. id)
end

local function seen()
	if type(W.db.hitchSeen) ~= "table" then W.db.hitchSeen = {} end
	return W.db.hitchSeen
end
local asked = {}
local function askOne(addr)
	local key, t, n = W.Key(addr), now(), 0
	if not key or key == Base.myKey() or sellers[key] or W.IsHidden(key) then return false end
	for k, at in pairs(asked) do
		if t - at >= ASK_AGAIN then asked[k] = nil else n = n + 1 end
	end
	if asked[key] or n >= ASK_MAX then return false end
	asked[key] = t
	local s = seen()[key]
	if s then
		s.n = (tonumber(s.n) or 0) + 1 -- questions without an answer
		if s.n > 3 then seen()[key] = nil end
	end
	return tell(addr, "Q", "0")
end
-- Asks the sellers met lately who said nothing yet: the channel only tells of each every two minutes. Returns whether anybody was asked.
function H.Ask()
	if not H.On() then return false end
	local list, any = {}, false
	for key, s in pairs(seen()) do
		if type(s) ~= "table" or type(s.addr) ~= "string" or time() - (tonumber(s.at) or 0) > SEEN_FOR then seen()[key] = nil
		elseif not sellers[key] and not asked[key] then list[#list + 1] = s end
	end
	table.sort(list, function(a, b) return a.at > b.at end)
	for i = 1, math.min(ASK_N, #list) do any = askOne(list[i].addr) or any end
	return any
end
local function remember(key, addr)
	local all, n, oldest = seen(), 0, nil
	all[key] = { addr = addr, at = time() }
	for k, s in pairs(all) do
		n = n + 1
		if not oldest or s.at < all[oldest].at then oldest = k end
	end
	if n > SEEN_MAX then all[oldest] = nil end
end

---------------------------------------------------------------------------
-- The sellers on duty
---------------------------------------------------------------------------

-- "Gadgetzan, Tanaris" -> a place of ours, or nil
local function placeOf(at)
	for _, part in ipairs({ at.text:match("^([^,]+),") or at.text, at.text:match(",%s*(.+)$") }) do
		local place = W.ValidDest(part, at.map > 0 and at.map or nil, at.x / 1000, at.y / 1000)
		if place ~= "Unknown" then return place end
	end
end
-- Yards from the player to a point, or nil and whether it is on another continent.
local function yardsTo(at)
	local c, x, y = W.WorldPos(W.MyPosition())
	local c2, x2, y2 = W.WorldPos(at.map, at.x / 1000, at.y / 1000)
	if not (c and c2) then return nil, false end
	if c ~= c2 then return nil, true end
	return math.sqrt((x - x2) ^ 2 + (y - y2) ^ 2), false
end

local hear = {}

function hear.H(addr, name, key, f)
	local at = { map = int(f[13], 0, 99999, 0), x = int(f[14], 0, 1000, 0), y = int(f[15], 0, 1000, 0), text = W.Clean(f[16], 40) }
	local does, letters = {}, tostring(f[2])
	for service, letter in pairs(LETTER) do does[service] = letters:find(letter, 1, true) ~= nil or nil end
	if f[3] ~= W.Faction() or not next(does) or not H.On() then
		if sellers[key] then sellers[key] = nil fire("list") end
		if mine and mine.key == key and mine.state == "asking" then H.End("closed") end
		return
	end
	if not sellers[key] then
		local n = 0
		for _ in pairs(sellers) do n = n + 1 end
		if n >= 200 then return end
	end
	local cities = {}
	for letter in tostring(f[10]):sub(1, 6):gmatch("%l") do
		local c = CITY[letter]
		if c and P.City(c[1]) then cities[c[1]] = c[2] end
	end
	local max = Base.NETK.MAX_PRICE
	local water, bread = tostring(f[11]):match("^(%d)(%d)$")
	sellers[key] = { key = key, name = name, addr = addr, at = now(), spot = at, place = placeOf(at), does = does, cities = cities,
		ahead = int(f[5], 0, 9, 0), helpers = int(f[6], 0, 39, 0),
		portal = math.max(CAST_MIN, int(f[7], 0, max, 0)), summon = math.max(CAST_MIN, int(f[8], 0, max, 0)), food = math.max(STACK_MIN, int(f[9], 0, max, 0)),
		water = tonumber(water) or 0, bread = tonumber(bread) or 0, pace = int(f[12], 1, 1800), trips = int(f[17], 0, 99999) }
	remember(key, addr)
	fire("list")
end
-- who else they heard: only a hint, so those are asked themselves
function hear.N(_, _, key, f, how)
	if how ~= "WHISPER" or not asked[key] or not H.On() then return end
	local n = 0
	for who in tostring(f[2]):gmatch("[^,]+") do
		n = n + 1
		if n <= 6 and W.CleanName(who) then askOne(address(who)) end
	end
end

function H.Sellers() return sellers end
-- What a seller offers: the seller, the place it goes to and its price; nil when they don't. code: the city, for a portal.
function H.Offer(key, service, code)
	local s = sellers[key or ""]
	if not s or not s.does[service] or W.IsHidden(key) then return nil end
	if service == "portal" then
		local c = s.cities[code or ""] and P.City(code)
		if not c then return nil end
		return s, c.place, s.portal
	end
	if service == "summon" and not s.place then return nil end
	return s, s.place, s[service]
end
-- Every summon and portal: { key, service, code, seller, place, price, state, far (another continent) }. Who is listed by WarDash's
-- own networks already is left out.
function H.Rows()
	local out = {}
	for key, s in pairs(sellers) do
		local state = s.ahead >= LINE_MAX and "busy" or "open"
		local _, far = yardsTo(s.spot)
		local function add(service, code)
			local _, place, price = H.Offer(key, service, code)
			if place then out[#out + 1] = { key = key, service = service, code = code, seller = s, place = place, price = price, state = state, far = service == "portal" and far } end
		end
		if not W.drivers[key] then add("summon") end
		if not P.Sellers()[key] then for code in pairs(s.cities) do add("portal", code) end end
	end
	return out
end
-- The Mages who bring food and water, as Eats.Couriers has them; fee: for each stack.
function H.Cooks()
	local out, Eats, map = {}, W.Eats, W.MyPosition()
	local level = Eats.MyLevel()
	-- they bring the best the buyer can use, or the rank under it
	local function rank(kind, n)
		local best = level and Eats.BestRank(kind, level)
		return best and n < math.max(1, best.rank - 1) and 0 or n
	end
	local known = {}
	for _, c in ipairs(Eats.Couriers()) do known[c.key] = true end
	for key, s in pairs(sellers) do
		local water, bread = rank("water", s.water), rank("food", s.bread)
		if s.does.food and s.ahead < LINE_MAX and not known[key] and not W.IsHidden(key) and water + bread > 0 then
			out[#out + 1] = { key = key, name = s.name, fee = s.food, maxWater = water, maxFood = bread, water = 0, food = 0, map = s.spot.map,
				place = s.place, sameZone = map ~= nil and map == s.spot.map, hitch = true }
		end
	end
	return out
end

---------------------------------------------------------------------------
-- The player's own trip { id, key, name, addr, service, place, price, order, from, state, ahead, eta, etaAt, here, castAt, openAt, box,
-- landed, paid, full, joined }. state: asking, accepted, then how it ended: done, timeout, declined, failed, cancelled, closed
---------------------------------------------------------------------------

local function atPlace(s, place)
	if W.AlreadyAt(place) then return true end
	local yards = s and yardsTo(s)
	return yards ~= nil and yards <= LANDED
end

function H.Block(key, service, code)
	local s, place, price = H.Offer(key, service, code)
	if not s then return "gone" end
	if H.Live() or P.Live() or W.RideActive() then return "active" end
	if s.ahead >= LINE_MAX then return "paused" end
	if service == "portal" and W.AlreadyAt(place) or service == "summon" and atPlace(s.spot, place) then return "here" end
	if service ~= "food" and W.InGroup() and not W.InGroupWith(key) then return "group" end
	local map, x, y = W.MyPosition()
	if not (map and x and y) or W.InInstance() then return "where" end
	return nil, s, place, price
end

local function point(map, x, y, words) return map, math.floor(x + 0.5), math.floor(y + 0.5), W.Clean(words, 40) end
local function join4(a, b, c, d) return a .. "~" .. b .. "~" .. c .. "~" .. d end

-- order (food): { water = stacks, food = stacks }
function H.Request(key, service, code, order)
	local why, s, place, price = H.Block(key, service, code)
	if why then return nil, why end
	if service == "food" then
		local n = order.water + order.food
		if n < 1 or n > STACKS_MAX then return nil, "rows" end
		price = price * n
	end
	local map, x, y = W.MyPosition()
	local from = join4(point(map, x * 1000, y * 1000, (W.DestHere())))
	local to = from
	if service == "portal" then to = join4(point(s.cities[code], 500, 500, place))
	elseif service == "summon" then to = join4(point(s.spot.map, s.spot.x, s.spot.y, s.spot.text)) end
	mine = { id = W.NewRideId(), key = key, name = s.name, addr = s.addr, service = service, place = service == "food" and (W.DestHere()) or place, spot = s.spot,
		price = price, order = order, state = "asking", at = now(), heardAt = now(), paid = 0 }
	tell(s.addr, "R", mine.id, LETTER[service], price, W.Faction(), W.Eats.MyLevel() or 0, from, to, order and order.water .. "" .. order.food or nil)
	fire("order")
	return mine
end

local function leaveLater(m)
	if not m.joined or W.db.autoLeave == false then return end
	W.After(5, function() W.AfterCombat(function()
		if W.InGroup() and W.InGroupWith(m.key) and not W.RideActive() and not P.Live() and not (H.Live() and mine.key == m.key) then W.Try("leave", W.LeaveGroup) end
	end) end)
end
function H.End(state)
	if not H.Live() then return end
	mine.state, mine.endedAt = state, now()
	if state == "done" then W.AddDeal({ at = time(), kind = mine.service, who = mine.name, dest = mine.place, paid = mine.paid > 0 and mine.paid or nil }) end
	leaveLater(mine)
	fire("order")
end
-- Calls it off; after the landing there is nothing to call off: then it only puts the trip away as paid.
function H.Cancel()
	if not H.Live() then return false end
	if mine.landed then
		mine.paid = math.max(mine.paid, mine.price)
		H.End("done")
		return true
	end
	if mine.state == "asking" then tell(mine.addr, "G", mine.id, "cancelled") else tell(mine.addr, "X", mine.id, "rider") end
	H.End("cancelled")
	return true
end

local function settle()
	if H.Live() and mine.landed and (mine.full or mine.service == "portal") then return H.End("done") end
	fire("order")
end

-- one seller's words about the one trip with them
local function trip(fn)
	return function(_, _, key, f, how)
		if how ~= "WHISPER" or not H.Live() or mine.key ~= key or mine.id ~= f[1] then return end
		mine.heardAt = now()
		fn(mine, f)
	end
end
local function onTheWay(m, eta) m.eta, m.etaAt = int(eta, 0, 21600), now() end

function hear.O(addr, _, key, f, how)
	if how ~= "WHISPER" then return end
	if not (H.Live() and mine.key == key and mine.id == f[1]) then
		if Base.rideId(f[1]) and Base.junkReply(key) then tell(addr, "D", f[1]) end -- (they answered too late)
		return
	end
	if mine.state ~= "asking" then return end
	mine.state, mine.at, mine.heardAt = "accepted", now(), now()
	onTheWay(mine, f[4])
	tell(mine.addr, "A", mine.id, mine.price)
	fire("order")
end
hear.P = trip(function(m, f) m.ahead = int(f[2], 0, 9, 0) fire("order") end)
hear.E = trip(function(m, f) onTheWay(m, f[2]) fire("order") end)
hear.C = trip(function(m, f) m.castAt, m.helpers = int(f[2], 1, 60) and now() or nil, int(f[3], 0, 39) fire("order") end)
hear.S = trip(function(m, f)
	if m.state ~= "accepted" then return end
	m.ahead = nil
	if f[2] == "arrived" then m.here = true
	elseif f[2] == "riding" then m.here, m.openAt, m.castAt = true, now(), nil
	elseif f[2] == "dropped" then m.landed = m.landed or now() return settle() end
	fire("order")
end)
hear.X = trip(function(m) H.End(m.landed and "done" or (m.joined or m.paid > 0) and "failed" or "declined") end)

W.On("PARTY_INVITE_REQUEST", function(inviter)
	local key = W.Key(W.CleanName(inviter))
	if not (H.Live() and mine.key == key and mine.service ~= "food") or W.db.autoAccept == false or W.InGroup() or W.InCombat() then return end
	if W.Mod("Net.Rides").acceptInvite() then mine.joined = true end
end)
W.On("CONFIRM_SUMMON", function()
	if H.Live() and mine.service == "summon" and mine.state == "accepted" then mine.box = now() fire("order") end
end)
W.On("CANCEL_SUMMON", function() if H.Live() then mine.box = nil fire("order") end end)

-- (Portals.Portals reads the trade window)
P.OnTrade(function(key, name)
	if not H.Live() or mine.state ~= "accepted" then return nil end
	local m = mine
	if m.key ~= key then
		if not m.full then fire("stranger", name) end
		return nil
	end
	return function(copper)
		m.paid = m.paid + copper
		if m.paid >= m.price then m.full = true end
		if m ~= mine then return end
		if m.service == "food" and m.full then return H.End("done") end -- (the food was in the same trade)
		settle()
	end
end)

---------------------------------------------------------------------------

local flood = {}
local function tooMany(key)
	local t, f = now(), flood[key]
	if not f or t - f.at >= FLOOD.s then
		for k, v in pairs(flood) do if t - v.at >= FLOOD.s then flood[k] = nil end end
		flood[key] = { at = t, n = 1 }
		return false
	end
	f.n = f.n + 1
	return f.n > FLOOD.n
end
W.On("CHAT_MSG_ADDON", function(prefix, text, how, sender)
	if W.Str(prefix) ~= PREFIX or not H.On() then return end
	text, how = W.Str(text), W.Str(how)
	if not text or #text > 255 or how ~= "CHANNEL" and how ~= "WHISPER" then return end
	local addr = address(sender)
	local name, key = W.CleanName(addr), W.Key(addr)
	if not (name and key) or key == Base.myKey() then return end
	local f = W.Split(text)
	local fn = table.remove(f, 1) == VERSION and hear[table.remove(f, 1) or ""]
	if not fn or tooMany(key) then return end
	W.Safe("hitch", fn, addr, name, key, f, how)
end)

local function tick()
	local t = now()
	join()
	for key, s in pairs(sellers) do if t - s.at > KEEP then sellers[key] = nil fire("list") end end
	if not mine then return end
	if not H.Live() then
		if t - mine.endedAt > 30 then mine = nil fire("order") end
		return
	end
	local m = mine
	if m.state == "asking" then
		if t - m.at > ANSWER then tell(m.addr, "G", m.id, "expired") H.End("timeout") end
		return
	end
	if not m.landed and m.service ~= "food" and (m.ahead or 0) == 0 and (m.service == "portal" and W.AlreadyAt(m.place) or m.service == "summon" and atPlace(m.spot, m.place)) then
		m.landed, m.box = t, nil
		tell(m.addr, "L", m.id)
		return settle()
	end
	if m.landed and t - m.landed > OWING then return H.End("done") end
	if not m.landed and t - m.heardAt > STALE then return H.Cancel() end
	if m.openAt and t - m.openAt > OPEN_FOR then m.openAt = nil fire("order") end -- (missed it: they can cast again)
end
W.OnLogin(function()
	pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
	W.Every(1, function() W.Safe("hitch", tick) end)
end)
