-- Module: Portals.Portals
-- Purpose: Mage portals. A Mage lists the cities they can open a portal to, at one price; a buyer asks for one, the Mage accepts and
--   invites them, the buyer pays by trade and clicks the portal. Everything goes over WarDash's own network (Net.Own): Wuber and Wyft
--   have no portals. The gold is moved by the players: nothing here touches the trade window, it only reads what was paid.
-- API (W.Portals): CITIES, City, Known, Offered, SetOffered, Price, SetPrice, Runes, On, SetOn, Paused, Orders, Order, Accept, Remove,
--   MarkPaid, Invite, InviteBlock, CastMacro, OnTrade; Sellers, Offer, Request, Block, Cancel, Mine, Live
-- Events: fires PORTALS ("list" | "asked" | "order" | "stranger", id or name)
-- Wire (Net.Own): channel PL (listing), PX (closed); whisper PR id city price, PA id price, PN id reason, PC id, PS id paid|open|done
-- Kept: W.Char().portals { price, off }, W.AddDeal (for History). Orders and being listed end with a /reload.
--
local _, W = ...
W.Module("Portals.Portals", { "Net.Base", "Net.Transport", "Net.Rides", "Net.Own" })
local Base, Own = W.Mod("Net.Base"), W.Mod("Net.Own")
local now, rideId = Base.now, Base.rideId
local P = {}
W.Portals = P

local RUNE = 17032             -- Rune of Portals: one for each portal
local DEFAULT_PRICE = 10000
local KEEP = 200               -- s a listing lives without a new one
local ANSWER = 60              -- s a Mage has to answer
local WAITING_MAX = 5          -- orders waiting for a Mage's answer
local STALE = 900              -- s an accepted order lives
local OPEN_FOR = 60            -- s the game keeps a portal open
local PRICE_KEPT = 360         -- s a buyer may still ask at a price they were shown
local GAP, EVERY = 5, 60       -- s between two listings: at least, and when nothing changed

-- code: one letter on the wire
P.CITIES = {
	{ code = "s", place = "Stormwind", spell = 10059, side = "A" },
	{ code = "i", place = "Ironforge", spell = 11416, side = "A" },
	{ code = "d", place = "Darnassus", spell = 11419, side = "A" },
	{ code = "o", place = "Orgrimmar", spell = 11417, side = "H" },
	{ code = "u", place = "Undercity", spell = 11418, side = "H" },
	{ code = "t", place = "Thunder Bluff", spell = 11420, side = "H" },
}
local byCode = {}
for _, c in ipairs(P.CITIES) do byCode[c.code] = c end
function P.City(code)
	local c = byCode[code or ""]
	return c and c.side == W.Faction() and c or nil
end

local function plain(fn, ...)
	if type(fn) ~= "function" then return nil end
	local ok, v = pcall(fn, ...)
	if ok then return W.Plain(v) end
end
local function fire(what, id) W.Fire("PORTALS", what, id) end
local function char()
	local ch = W.Char()
	if type(ch.portals) ~= "table" then ch.portals = {} end
	if type(ch.portals.off) ~= "table" then ch.portals.off = {} end
	return ch.portals
end
local function record(who, place, paid, gave)
	W.AddDeal({ at = time(), kind = "portal", who = who, dest = place, paid = paid and paid > 0 and paid or nil, gave = gave or nil })
end
local function badPlace() return W.InInstance() or W.InBattleground() end

---------------------------------------------------------------------------
-- The Mage: what they sell
---------------------------------------------------------------------------

local on, orders, shown = false, {}, {}
local said = { at = -100, nextAt = 0, sig = nil }

-- The portals this Mage has learned.
function P.Known()
	local out = {}
	for _, c in ipairs(P.CITIES) do
		if P.City(c.code) and (plain(IsPlayerSpell, c.spell) == true or plain(IsSpellKnown, c.spell) == true) then out[#out + 1] = c end
	end
	return out
end
function P.Offered(code) return char().off[code] ~= true end
function P.SetOffered(code, yes)
	char().off[code] = not yes or nil
	fire("list")
end
function P.Price()
	local p = W.Int(char().price)
	return p and math.max(W.LOWEST_FARE, math.min(Base.NETK.MAX_PRICE, p)) or DEFAULT_PRICE
end
function P.SetPrice(copper)
	char().price = math.max(W.LOWEST_FARE, math.min(Base.NETK.MAX_PRICE, math.floor(copper)))
	fire("list")
	return P.Price()
end
-- Runes in the bags; nil when the game does not say.
function P.Runes()
	return W.Num(plain(type(C_Item) == "table" and C_Item.GetItemCount or GetItemCount, RUNE))
end

function P.On() return on end
-- Why buyers can't ask just now, or nil.
function P.Paused()
	if P.Runes() == 0 then return "runes" end
	if badPlace() then return "instance" end
	if W.OnTaxi() then return "flight" end
	return nil
end
local function codes()
	local out = {}
	for _, c in ipairs(P.Known()) do if P.Offered(c.code) then out[#out + 1] = c.code end end
	return table.concat(out)
end

local function listing()
	if not on or codes() == "" then return nil end
	local place, map, x, y = (W.DestHere()), W.MyPosition()
	local waiting = 0
	for _, o in ipairs(orders) do if not o.openAt then waiting = waiting + 1 end end
	return { W.Faction(), W.RulesetSure() or "", place or "", map or 0, x and math.floor(x * 1000 + 0.5) or 0, y and math.floor(y * 1000 + 0.5) or 0,
		codes(), P.Price(), P.Paused() and "p" or "o", waiting }
end
local function say()
	local l = listing()
	if not l then
		if said.sig then said.sig = nil Own.Say("PX") end
		return
	end
	if not Own.Online() or now() - said.at < GAP then return end
	-- (a step to the side is nothing new)
	local sig = table.concat({ l[3], l[4], l[7], l[8], l[9], l[10] }, "|")
	if sig == said.sig and now() < said.nextAt then return end
	if Own.Say("PL", unpack(l)) then
		said.sig, said.at, said.nextAt = sig, now(), now() + EVERY + math.random() * 10
		shown[l[8]] = now()
	end
end
Own.OnAsk(function() if now() - said.at > 8 then said.nextAt = 0 end end)

-- The advert: "Selling portals to Orgrimmar, Undercity and Thunder Bluff, 50s each. Whisper me." English: it goes to other players' chat.
function P.AdvertCities()
	local t = {}
	for _, c in ipairs(P.CITIES) do if P.City(c.code) and codes():find(c.code, 1, true) then t[#t + 1] = c.place end end
	-- (none learned: the editor's preview on another character)
	if #t == 0 then for _, c in ipairs(P.CITIES) do if P.City(c.code) then t[#t + 1] = c.place end end end
	local tail = table.remove(t)
	return #t > 0 and table.concat(t, ", ") .. " and " .. tail or tail or ""
end
function P.AdvertText()
	local vars = { cities = P.AdvertCities(), price = W.Money(P.Price()) }
	return W.Messages.Own("portalad", vars) or W.Messages.Fill(W.Messages.KINDS.portalad.default, vars)
end
-- W.Adverts.Plan's plan, or nil and why: also "closed", "paused"
function P.AdvertPlan()
	if not on then return nil, "closed" end
	if P.Paused() then return nil, "paused" end
	return W.Adverts.Plan(P.AdvertText())
end

-- Listed or not. Returns whether it worked, else why: "none" (no portal learned, or none ticked)
function P.SetOn(yes)
	if yes and codes() == "" then return false, "none" end
	on = yes == true
	if not on then while orders[1] do P.Remove(orders[1].id) end end
	say()
	fire("list")
	return true
end

---------------------------------------------------------------------------
-- The Mage: orders { id, buyer (as whispers need it), name, key, city, price, state "waiting" | "accepted", paid, full, openAt }
---------------------------------------------------------------------------

function P.Orders() return orders end
function P.Order(id)
	for i, o in ipairs(orders) do if o.id == id then return o, i end end
end
local function orderOf(key)
	for _, o in ipairs(orders) do if o.key == key then return o end end
end
local function drop(o)
	local _, i = P.Order(o.id)
	if not i then return end
	table.remove(orders, i)
	fire("order", o.id)
end

Own.On("WHISPER", "PR", function(addr, name, key, f)
	local id, c, price = rideId(f[1]), P.City(f[2]), W.Int(f[3])
	if not id then return end
	local function no(why) if Base.junkReply(key) then Own.Tell(addr, "PN", id, why) end end
	if not on or W.Drive.BlockEntry(key) then return no("closed") end
	if P.Paused() then return no(P.Paused() == "runes" and "runes" or "closed") end
	if not c or not codes():find(c.code, 1, true) then return no("closed") end
	local current = P.Price()
	if not price or price < current and not (shown[price] and now() - shown[price] <= PRICE_KEPT) then return no("price") end
	local old = orderOf(key)
	if old and old.id == id then return end
	if old and old.state == "accepted" and not old.openAt then return no("busy") end
	if old then drop(old) end
	local waiting = 0
	for _, o in ipairs(orders) do if o.state == "waiting" then waiting = waiting + 1 end end
	if waiting >= WAITING_MAX then return no("busy") end
	orders[#orders + 1] = { id = id, buyer = addr, name = name, key = key, city = c, price = math.min(price, current), state = "waiting", at = now(), paid = 0 }
	fire("asked", id)
end)
Own.On("WHISPER", "PC", function(_, _, key, f)
	local o = P.Order(f[1])
	if o and o.key == key then
		if o.paid > 0 then record(o.name, o.city.place, o.paid, true) end
		return drop(o)
	end
	local m = P.Mine()
	if m and m.key == key and m.id == f[1] then P.End("cancelled") end
end)

-- Why this buyer can't be invited now, or nil: "grouped", "combat", "instance", "blocked", "group" (full, a raid, or not the leader)
function P.InviteBlock(o)
	if W.InGroupWith(o.key) then return "grouped" end
	if W.InCombat() then return "combat" end
	if badPlace() then return "instance" end
	if W.IsBlocked("invite") then return "blocked" end
	if W.InGroup() and (plain(IsInRaid) == true or plain(UnitIsGroupLeader, "player") ~= true or (W.Num(plain(GetNumGroupMembers)) or 5) >= 5) then return "group" end
	return nil
end
function P.Invite(id)
	local o = P.Order(id)
	if not o or o.state ~= "accepted" then return false, "order" end
	local why = P.InviteBlock(o)
	if why then return false, why end
	local ok, sent = W.Try("invite", W.Invite, o.buyer)
	fire("order", id)
	return ok == true and sent == true
end
function P.Accept(id)
	local o = P.Order(id)
	if not o or o.state ~= "waiting" then return false end
	o.state, o.at = "accepted", now()
	Own.Tell(o.buyer, "PA", id, o.price)
	P.Invite(id)
	fire("order", id)
	return true
end
-- Declines an order that waits, calls off one that was accepted, or puts away one whose portal was opened.
function P.Remove(id)
	local o = P.Order(id)
	if not o then return end
	if o.openAt then record(o.name, o.city.place, o.paid, true)
	elseif o.state == "waiting" then Own.Tell(o.buyer, "PN", id, "busy")
	else Own.Tell(o.buyer, "PC", id) end
	drop(o)
end

local function paidBy(o, copper)
	o.paid = o.paid + copper
	if not o.full and o.paid >= o.price then
		o.full = true
		Own.Tell(o.buyer, "PS", o.id, "paid")
	end
	fire("order", o.id)
end
function P.MarkPaid(id)
	local o = P.Order(id)
	if o and not o.full then paidBy(o, math.max(0, o.price - o.paid)) end
end

-- The macro that casts this order's portal ("/cast Portal: Stormwind" in the game's language), or nil: only the group can use it.
function P.CastMacro(id)
	local o = P.Order(id)
	if not o or o.state ~= "accepted" or not W.InGroupWith(o.key) then return nil end
	local name = type(C_Spell) == "table" and W.Str(plain(C_Spell.GetSpellName, o.city.spell)) or W.Str(plain(GetSpellInfo, o.city.spell))
	if not name or name == "" or name:find("[%c|;/\\%[%]]") then return nil end
	return "/cast " .. name
end
W.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spell)
	if W.Plain(unit) ~= "player" or #orders == 0 then return end
	spell = W.Num(spell)
	for _, o in ipairs(orders) do
		-- one portal serves everybody in the group who goes there
		if o.state == "accepted" and o.city.spell == spell and W.InGroupWith(o.key) then
			o.openAt = now()
			Own.Tell(o.buyer, "PS", o.id, "open")
			fire("order", o.id)
		end
	end
end)

---------------------------------------------------------------------------
-- The buyer: the Mages about
---------------------------------------------------------------------------

local sellers, mine = {}, nil

Own.On("CHANNEL", "PL", function(addr, name, key, f)
	local price, map = W.Int(f[8]), W.Int(f[4]) or 0
	local ours = W.RulesetSure()
	if f[1] ~= W.Faction() or ours and f[2] ~= "" and f[2] ~= ours or not price or price < W.LOWEST_FARE or price > Base.NETK.MAX_PRICE then
		sellers[key] = nil
		return
	end
	local n, offered = 0, {}
	for code in tostring(f[7]):sub(1, 6):gmatch("%a") do
		if P.City(code) and not offered[code] then offered[code], n = true, n + 1 end
	end
	if n == 0 then sellers[key] = nil return end
	if not sellers[key] then
		local count = 0
		for _ in pairs(sellers) do count = count + 1 end
		if count >= 200 then return end
	end
	sellers[key] = { key = key, name = name, addr = addr, from = (W.ValidDest(f[3], map > 0 and map or nil, (W.Int(f[5]) or 0) / 1000, (W.Int(f[6]) or 0) / 1000)),
		map = map, offered = offered, price = price, state = f[9] == "p" and "paused" or "open", queue = math.min(20, W.Int(f[10]) or 0), at = now() }
	fire("list")
end)
Own.On("CHANNEL", "PX", function(_, _, key)
	sellers[key] = nil
	if mine and mine.key == key and mine.state == "asking" then return P.End("closed") end
	fire("list")
end)

function P.Sellers() return sellers end
-- The seller of a table row ("<mage>:<city>") and the city, while both are there.
function P.Offer(key, code)
	local s = sellers[key or ""]
	if s and s.offered[code or ""] and not W.IsHidden(key) then return s, P.City(code) end
end
-- Whether the buyer stands where the Mage does.
function P.Near(s)
	local map = W.MyPosition()
	return map ~= nil and map == s.map or W.SamePlace((W.DestHere()), s.from) == true
end

local LIVE = { asking = true, accepted = true }
-- The buyer's order { id, key, name, addr, city, price, from, state, paid, full, openAt }. state: asking, accepted, then how it ended:
-- done, declined (why), timeout, cancelled, closed
function P.Mine() return mine end
function P.Live() return mine ~= nil and LIVE[mine.state] == true end
Own.Use(function() return on or P.Live() end)

function P.Block(key, code)
	local s, c = P.Offer(key, code)
	if not s then return "gone" end
	if P.Live() or W.RideActive() or W.Hitch.Live() then return "active" end
	if s.state == "paused" then return "paused" end
	if W.AlreadyAt(c.place) then return "here" end
	if W.InGroup() and not W.InGroupWith(key) then return "group" end
	if not Own.Online() then return "offline" end
	return nil, s, c
end

function P.Request(key, code)
	local why, s, c = P.Block(key, code)
	if why then return nil, why end
	mine = { id = W.NewRideId(), key = key, name = s.name, addr = s.addr, city = c, price = s.price, from = s.from, state = "asking", at = now(), paid = 0 }
	Own.Tell(s.addr, "PR", mine.id, code, s.price)
	fire("order", mine.id)
	return mine
end

-- Leaves the Mage's group, if it was joined for the portal.
local function leaveLater(m)
	if not m.joined or W.db.autoLeave == false then return end
	W.After(5, function() W.AfterCombat(function()
		if W.InGroup() and W.InGroupWith(m.key) and not W.RideActive() and not (P.Live() and mine.key == m.key) then W.Try("leave", W.LeaveGroup) end
	end) end)
end
function P.End(state, why)
	if not P.Live() then return end
	mine.state, mine.why, mine.endedAt = state, why, now()
	if state == "done" then record(mine.name, mine.city.place, mine.paid) end
	leaveLater(mine)
	fire("order", mine.id)
end
function P.Cancel()
	if not P.Live() then return false end
	Own.Tell(mine.addr, "PC", mine.id)
	P.End("cancelled")
	return true
end

local function fromMage(key, id) return P.Live() and mine.key == key and mine.id == id and mine or nil end
Own.On("WHISPER", "PA", function(addr, _, key, f)
	local m, price = fromMage(key, f[1]), W.Int(f[2])
	if not m then
		if rideId(f[1]) and Base.junkReply(key) then Own.Tell(addr, "PC", f[1]) end -- (they answered too late)
		return
	end
	if m.state ~= "asking" then return end
	m.state, m.at = "accepted", now()
	if price and price >= 0 and price < m.price then m.price = price end -- never more than was asked for
	fire("order", m.id)
end)
Own.On("WHISPER", "PN", function(_, _, key, f)
	if fromMage(key, f[1]) then P.End("declined", f[2]) end
end)
Own.On("WHISPER", "PS", function(_, _, key, f)
	local m = fromMage(key, f[1])
	if m and m.state == "accepted" then
		if f[2] == "paid" then m.full = true
		elseif f[2] == "open" then m.openAt = now()
		else return end
		return fire("order", m.id)
	end
	local o = P.Order(f[1])
	if o and o.key == key and f[2] == "done" and o.openAt then P.Remove(o.id) end
end)

-- the group invite of the Mage who was asked, and of nobody else: it says yes too, and may come before the PA does
W.On("PARTY_INVITE_REQUEST", function(inviter)
	local key = W.Key(W.CleanName(inviter))
	if not (P.Live() and mine.key == key) or W.db.autoAccept == false or W.InGroup() or W.InCombat() then return end
	if W.Mod("Net.Rides").acceptInvite() then mine.joined = true end
end)

---------------------------------------------------------------------------
-- Paying: what the trade window held when the game said the trade is done
---------------------------------------------------------------------------

local trade
local payers = {}
-- P.OnTrade(fn(key, name)): asked when a trade opens with somebody who is none of ours; returns what to call with the copper paid, or nil
function P.OnTrade(fn) payers[#payers + 1] = fn end
local function copper(fn) return math.max(0, W.Num(plain(fn)) or 0) end
local function held()
	local mineNow, theirs = copper(GetPlayerTradeMoney), copper(GetTargetTradeMoney)
	return math.max(0, trade.order and theirs - mineNow or mineNow - theirs)
end
W.On("TRADE_SHOW", function()
	trade = nil
	local name = W.UnitName("NPC")
	local key = W.Key(name)
	if not key then return end
	local o = orderOf(key)
	if o and o.state == "accepted" then
		trade = { order = o, money = 0 }
	elseif P.Live() and mine.state == "accepted" then
		if mine.key == key then trade = { mine = mine, money = 0 }
		elseif not mine.full then fire("stranger", name) end
	else
		for _, fn in ipairs(payers) do
			local pay = fn(key, name)
			if pay then trade = { pay = pay, money = 0 } return end
		end
	end
end)
W.On("TRADE_MONEY_CHANGED", function() if trade and not trade.closedAt then trade.money = held() end end)
W.On("PLAYER_TRADE_MONEY", function() if trade and not trade.closedAt then trade.money = held() end end)
W.On("TRADE_ACCEPT_UPDATE", function(me, them)
	if not trade or trade.closedAt then return end
	trade.accepted = (W.Num(me) == 1 or W.Num(them) == 1) and held() or nil
end)
W.On("TRADE_CLOSED", function() if trade and not trade.closedAt then trade.closedAt = now() end end)
W.On("UI_INFO_MESSAGE", function(a, b)
	local line = W.Str(b) or W.Str(a)
	if not trade or not line or line ~= ERR_TRADE_COMPLETE then return end
	local t = trade
	trade = nil
	if t.closedAt and now() - t.closedAt > 5 then return end
	local got = t.accepted or t.money
	if got <= 0 then return end
	if t.pay then return t.pay(got) end
	if t.order then return paidBy(t.order, got) end
	t.mine.paid = t.mine.paid + got
	if t.mine.paid >= t.mine.price then t.mine.full = true end
	fire("order", t.mine.id)
end)

---------------------------------------------------------------------------
-- Once a second
---------------------------------------------------------------------------

local function arrived()
	if P.Live() and mine.state == "accepted" and mine.openAt and W.AlreadyAt(mine.city.place) then
		Own.Tell(mine.addr, "PS", mine.id, "done")
		P.End("done")
	end
end

local function tick()
	local t = now()
	say()
	for i = #orders, 1, -1 do
		local o = orders[i]
		if o.state == "waiting" and t - o.at > ANSWER + 10 then drop(o)
		elseif o.openAt and t - o.openAt > 300 or not o.openAt and o.state == "accepted" and t - o.at > STALE then P.Remove(o.id) end
	end
	for key, s in pairs(sellers) do
		if t - s.at > KEEP then sellers[key] = nil fire("list") end
	end
	arrived()
	if P.Live() then
		if mine.state == "asking" and t - mine.at > ANSWER then
			Own.Tell(mine.addr, "PC", mine.id)
			P.End("timeout")
		elseif mine.state == "accepted" and t - (mine.openAt or mine.at) > STALE then
			P.Cancel()
		elseif mine.openAt and t - mine.openAt > OPEN_FOR then
			mine.openAt = nil -- (missed it: the Mage can open another)
			fire("order", mine.id)
		end
	elseif mine and t - mine.endedAt > 30 then
		mine = nil
		fire("order")
	end
end
W.OnLogin(function() W.Every(1, function() W.Safe("portals", tick) end) end)
