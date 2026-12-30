-- Module: Net.Own
-- Purpose: WarDash's own network, beside the one shared with Wuber and Wyft: its own message prefix and its own hidden channel. It carries
--   what the others refuse or do not know: fares under W.MIN_PRICE and Mage portals (Portals.Portals). Nothing of it is ever sent under
--   the shared prefix. A player heard here runs WarDash (Mod.Peer): the messages of a ride with them go under this prefix too.
-- API: W.OWN_PREFIX, Mod.Say, Mod.Tell, Mod.On, Mod.Ask, Mod.OnAsk, Mod.Online, Mod.Trouble, Mod.Use, Mod.Peer, Mod.lowest, Mod.isName,
--   Mod.carries, Mod.rideWhisper, Mod.holds, Mod.beaconFor, Mod.AddName (one more channel to hide, move and leave like ours), Mod.Raw (a
--   whisper under another prefix, in the same queue)
-- Wire: "<kind>~1~<fields>" as the shared network writes it.
--   channel: D (a Warlock's listing, the same fields as the shared D), X (closed), Q (who is there?), and what Mod.On adds
--   whisper: the ride kinds (RIDE below), handed to Net.Inbox, and what Mod.On adds
--
local _, W = ...
local Mod = W.Module("Net.Own", { "Net.Base", "Net.Beacons", "Net.Inbox", "Net.Channels" })
local Base, Beacons = W.Mod("Net.Base"), W.Mod("Net.Beacons")
local address, now, joinReady, myKey, fb = Base.address, Base.now, Base.joinReady, Base.myKey, Base.fb
local str, num = W.Str, W.Num

W.OWN_PREFIX = "WARDASH"

local PEER_KEEP = 900   -- s a player counts as one with WarDash after we last heard them here
local EVERY = 60        -- s between two listings of ours that say nothing new (longer with many sellers about: every())
local GAP = 5           -- s between two listings of ours at least
local ASK_GAP = 60      -- s between two questions of ours
local QUIET = 8         -- s after a listing of ours in which a question needs no answer
local IDLE = 120          -- s after the last use the channel is left again
local TRIES = 10        -- a throttled or locked message is tried this often
local FLOOD = { n = 12, s = 10 } -- messages read from one player: n in s seconds

-- the messages of one ride, both ways
local RIDE = { R = true, A = true, N = true, C = true, S = true, P = true, T = true, B = true, G = true, V = true, L = true, Y = true, U = true }

---------------------------------------------------------------------------
-- Who has WarDash
---------------------------------------------------------------------------

local function peers()
	if type(W.db) ~= "table" then return {} end
	if type(W.db.ownPeers) ~= "table" then W.db.ownPeers = {} end -- (kept through a /reload: a ride under way goes on here)
	return W.db.ownPeers
end
local function heardPeer(key) peers()[key] = time() end

function Mod.Peer(key)
	local at = key and num(peers()[key])
	return at ~= nil and math.abs(time() - at) <= PEER_KEEP
end
-- The lowest fare this player's addon takes.
function Mod.lowest(key) return Mod.Peer(key) and W.LOWEST_FARE or W.MIN_PRICE end
function Mod.carries(kind, target) return RIDE[kind] == true and Mod.Peer(W.Key(target)) end

-- My own listing for a player with WarDash, when the shared network may not have it.
function Mod.beaconFor(key)
	local b = Mod.Peer(key) and W.DriverBeacon() or nil
	if b and b.only and not b.only[key] then return nil end
	return b
end

-- A Warlock listed here under the shared network's lowest fare: their "closed" over there does not count.
function Mod.holds(key)
	local d = W.drivers[key]
	return d ~= nil and d.own == true and d.price < W.MIN_PRICE
end

---------------------------------------------------------------------------
-- The channel: one for each faction; a name the game refuses gives way to the next
---------------------------------------------------------------------------

local NAMES = { "WarDashRide", "WarDashRideB", "WarDashRideC" }
local chan = { n = 1, online = false, nextJoin = 0, fails = 0, trouble = nil }

local function channelName()
	local side = W.Faction()
	return side ~= "" and NAMES[chan.n] .. side or nil
end
local moreNames = {}
function Mod.AddName(fn) moreNames[#moreNames + 1] = fn end
function Mod.isName(name)
	name = str(name)
	name = name and name:lower():gsub("^%d+%.%s*", "")
	for _, n in ipairs(NAMES) do
		if name == n:lower() .. "h" or name == n:lower() .. "a" then return true end
	end
	for _, fn in ipairs(moreNames) do if name and fn(name) then return true end end
	return false
end
local function index()
	local name = channelName()
	if not name or type(GetChannelName) ~= "function" then return nil end
	local ok, id = pcall(GetChannelName, name)
	id = ok and num(id) or nil
	return id and id > 0 and id or nil
end
local function held()
	local res, n = { pcall(GetChannelList) }, 0
	for i = 2, res[1] and table.maxn(res) or 0, 3 do if num(res[i]) then n = n + 1 end end
	return n
end

function Mod.Online() return chan.online end
-- Why not (nil: on, or still joining): "full" (no room for another channel), "refused"
function Mod.Trouble() return not chan.online and chan.trouble or nil end

-- The channel is held while WarDash is in use: its window open, selling, a ride or a portal under way. Mod.Use(fn): one more reason.
local uses = {
	function() return W.Mod("Net.ChannelSlots").inUse() end,
	function() return W.DriverBeacon() ~= nil end,
	function() return W.RideActive() end,
}
function Mod.Use(fn) uses[#uses + 1] = fn end
local function inUse()
	for _, fn in ipairs(uses) do if fn() then return true end end
	return false
end

local function refused()
	chan.online, chan.fails, chan.trouble = false, 0, "refused"
	local name = channelName()
	if name and index() then Base.leaveOurs(name) end
	chan.n = chan.n + 1
	chan.nextJoin = now() + 5
	if chan.n > #NAMES then chan.n, chan.nextJoin = 1, now() + 600 end
end

local function join()
	if inUse() then
		if not chan.usedAt or now() - chan.usedAt > IDLE then chan.start = now() end
		chan.usedAt = now()
	elseif not chan.usedAt or now() - chan.usedAt > IDLE then
		if index() then Base.leaveOurs(channelName()) end
		if chan.online then
			chan.online = false
			W.Fire("OWN_NETWORK", false)
		end
		return
	end
	if index() then
		if not chan.online then
			chan.online, chan.fails, chan.trouble = true, 0, nil
			W.HideChannel(channelName())
			Mod.Ask(true)
			W.Fire("OWN_NETWORK", true)
		end
		return
	end
	if chan.online then
		chan.online = false
		W.Fire("OWN_NETWORK", false)
	end
	if now() < chan.nextJoin or not channelName() then return end
	-- the shared network goes first
	if not joinReady() or not W.OnNetwork() and now() - chan.start < 12 then return end
	if held() >= W.Mod("Net.Channels").limit() then
		chan.trouble, chan.nextJoin = "full", now() + 30
		return
	end
	local fn = JoinTemporaryChannel or JoinChannelByName
	if type(fn) ~= "function" then return end
	chan.fails, chan.nextJoin = chan.fails + 1, now() + 15
	if chan.fails > 3 then return refused() end
	pcall(fn, channelName())
end

local REFUSED = { WRONG_PASSWORD = true, BANNED = true, NOT_ALLOWED_IN_CHANNEL = true }
W.On("CHAT_MSG_CHANNEL_NOTICE", function(kind, _, _, chanString, _, _, _, _, chanBase)
	if not REFUSED[str(kind) or ""] then return end
	local name = channelName()
	local about = str(chanBase) and chanBase ~= "" and chanBase or str(chanString)
	if name and about and about:lower():gsub("^%d+%.%s*", "") == name:lower() then W.Safe("own channel", refused) end
end)

---------------------------------------------------------------------------
-- Sending: one message a second, whispers first
---------------------------------------------------------------------------

local queue = {}
local LOCKED, THROTTLED = 11, { [3] = true, [8] = true, [9] = true }

-- same: a waiting message with the same mark gives way to the newer one
local function put(first, item)
	for i, q in ipairs(queue) do
		if q.same == item.same then
			queue[i] = item
			return true
		end
	end
	if #queue >= 60 then return false end
	if first then
		local i = 1
		while queue[i] and queue[i].target do i = i + 1 end
		table.insert(queue, i, item)
	else
		queue[#queue + 1] = item
	end
	return true
end

-- To everybody in the channel.
function Mod.Say(kind, ...)
	if not chan.online then return false end
	return put(false, { text = W.Encode(kind, ...), same = kind })
end
-- To one player. id: the order it is about (a newer message of that kind about it replaces a waiting one)
function Mod.Tell(name, kind, id, ...)
	local target = address(name)
	local key = W.Key(target)
	if not key or key == myKey() then return false end
	return put(true, { text = W.Encode(kind, id, ...), target = target, key = key, same = kind .. ":" .. key .. ":" .. tostring(id) })
end

function Mod.Raw(prefix, name, text, same)
	local target = address(name)
	local key = W.Key(target)
	if not key or key == myKey() or #text > 255 then return false end
	return put(true, { prefix = prefix, text = text, target = target, key = key, same = prefix .. ":" .. key .. ":" .. same })
end

local function flush()
	local q = queue[1]
	if not q or type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then return end
	local to = q.target or index()
	if not to then table.remove(queue, 1) return end
	local out = { pcall(C_ChatInfo.SendAddonMessage, q.prefix or W.OWN_PREFIX, q.text, q.target and "WHISPER" or "CHANNEL", to) }
	local res = nil -- (false is an answer too)
	if out[1] and table.maxn(out) >= 2 then res = W.Plain(out[table.maxn(out)]) end
	q.tries = (q.tries or 0) + 1
	if (res == LOCKED or THROTTLED[res or 0]) and q.tries < TRIES then return end
	table.remove(queue, 1)
	if q.key then fb.whispered[q.key] = now() end -- ("No player named" about them stays out of the chat window)
end

---------------------------------------------------------------------------
-- My own listing
---------------------------------------------------------------------------

local said = { at = -100, nextAt = 0, sig = nil }
local answers = {}

local function sellers()
	local n = 0
	for _, d in pairs(W.drivers) do if d.own then n = n + 1 end end
	return n
end
local function every() return math.min(150, math.max(EVERY, 2 * sellers())) + math.random() * 10 end

local function list()
	local b = W.DriverBeacon()
	if b and b.only then b = nil end
	if not b then
		if said.sig then said.sig = nil Mod.Say("X") end
		return
	end
	if not chan.online or now() - said.at < GAP then return end
	local sig = Beacons.signature(b)
	if sig == said.sig and now() < said.nextAt then return end
	if Mod.Say("D", Beacons.beaconArgs(b, "")) then
		said.sig, said.at, said.nextAt = sig, now(), now() + every()
		Beacons.noteShown(b.price)
	end
end

-- "Who is there?" Everybody with something to sell answers with their listing. first: just joined
function Mod.Ask(first)
	if not chan.online or not first and now() - (chan.askedAt or -100) < ASK_GAP then return false end
	chan.askedAt = now()
	return Mod.Say("Q")
end
function Mod.OnAsk(fn) answers[#answers + 1] = fn end
Mod.OnAsk(function()
	if now() - said.at > QUIET then said.nextAt = 0 end
end)

---------------------------------------------------------------------------
-- Hearing
---------------------------------------------------------------------------

local handlers = { CHANNEL = {}, WHISPER = {} }
-- Mod.On("CHANNEL" | "WHISPER", kind, fn(addr, name, key, fields))
function Mod.On(how, kind, fn) handlers[how][kind] = fn end

local flood = {}
local function tooMany(key)
	local f, t = flood[key], now()
	if not f or t - f.at >= FLOOD.s then
		if not f then
			for k, v in pairs(flood) do if t - v.at >= FLOOD.s then flood[k] = nil end end
		end
		flood[key] = { at = t, n = 1 }
		return false
	end
	f.n = f.n + 1
	return f.n > FLOOD.n
end

local function read(text)
	text = str(text)
	if not text or #text > 255 then return nil end
	local p = W.Split(text)
	if W.Int(p[2]) ~= W.PROTO then return nil end
	return table.remove(p, 1), p, table.remove(p, 1)
end

-- (Net.Inbox) Whether a message under our prefix is one of a ride: then it is read like one under the shared prefix.
function Mod.rideWhisper(text, how, sender)
	local kind = read(text)
	local key = W.Key(address(sender))
	if how ~= "WHISPER" or not RIDE[kind or ""] or not key or key == myKey() then return false end
	heardPeer(key)
	return true
end

Mod.On("CHANNEL", "D", function(addr, name, key, f) Beacons.heardBeacon(addr, name, key, f, W.PROTO, "OWN") end)
Mod.On("CHANNEL", "X", function(_, _, key)
	local d = W.drivers[key]
	if not (d and d.own) then return end
	W.drivers[key] = nil
	W.Fire("DRIVERS")
end)
Mod.On("CHANNEL", "Q", function()
	if chan.answering then return end
	chan.answering = true
	W.After(0.5 + math.random() * 3, function()
		chan.answering = false
		for _, fn in ipairs(answers) do W.Safe("own answer", fn) end
	end)
end)

W.On("CHAT_MSG_ADDON", function(prefix, text, how, sender, _, _, _, chanName)
	if str(prefix) ~= W.OWN_PREFIX then return end
	how = str(how)
	local addr = address(sender)
	local name, key = W.CleanName(addr), W.Key(addr)
	if not (handlers[how or ""] and name and key) or key == myKey() then return end
	if how == "CHANNEL" and str(chanName) and not Mod.isName(chanName) then return end
	local kind, f = read(text)
	local fn = kind and handlers[how][kind]
	if not fn or tooMany(key) then return end
	heardPeer(key)
	W.Safe("own network " .. kind, fn, addr, name, key, f)
end)

---------------------------------------------------------------------------

W.OnLogin(function()
	pcall(C_ChatInfo.RegisterAddonMessagePrefix, W.OWN_PREFIX)
	for key in pairs(peers()) do if not Mod.Peer(key) then W.db.ownPeers[key] = nil end end
	W.Every(1, function()
		W.Safe("own channel", join)
		W.Safe("own listing", list)
		W.Safe("own sending", flush)
	end)
end)
