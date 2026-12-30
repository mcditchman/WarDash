-- Several players in one test, each with an own copy of an addon in an own stand-in game (tools/game.lua), who hear each other's addon
-- messages, invite each other and trade.
-- usage: local T = assert(loadfile(dir .. "/tools/players.lua"))(dir)
local dir = ...
local failed, players, order, wire, groups = 0, {}, {}, {}, {}
local function check(what, got, want)
	if want == nil then want = true end
	local ok = got == want
	if not ok then failed = failed + 1 end
	print((ok and "ok   " or "FAIL ") .. what .. (ok and "" or ": got " .. tostring(got) .. ", want " .. tostring(want)))
end

unpack = unpack or table.unpack
-- "Moss-Gate" and "Moss Gate-Realm" are Moss Gate
local function plain(who) return (tostring(who):gsub("%-Realm$", ""):gsub("%-", " ")) end
local function gone(what, got) check(what, got == nil) end
local real = loadfile
local function player(name, class, from, toc, addon)
	local env = setmetatable({ CLASS = class, ADDON = addon, arg = { from, toc } }, { __index = _G })
	env._G = env
	-- (what the stand-in changes in the game's own tables stays the same for all: string.format, table.maxn)
	env.loadfile = function(path)
		local f, err = real(path)
		if not f then return nil, err end
		if setfenv then setfenv(f, env) else debug.setupvalue(f, 1, env) end
		return f
	end
	local me = { name = name, env = env, chans = { "General - Tanaris", "Trade - City" }, spells = {}, inbox = {}, mail = {}, zone = { "Tanaris", "Gadgetzan", 71 } }
	players[name], order[#order + 1] = me, me
	me.G = env.loadfile(dir .. "/tools/game.lua")()
	me.W = me.G.W
	env.DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) me.mail[#me.mail + 1] = tostring(t) end }
	env.UIErrorsFrame = { AddMessage = function() end }
	env.StaticPopup_Show = function() end
	env.ERR_TRADE_COMPLETE = "Trade complete."
	local function mates()
		local t = {}
		for _, n in ipairs(groups[name] or {}) do if n ~= name then t[#t + 1] = n end end
		return t
	end
	env.UnitName = function(u)
		if u == "player" then return name end
		if u == "NPC" then return me.trading end
		local i = tostring(u):match("^party(%d)$")
		return i and mates()[tonumber(i)] or nil
	end
	env.UnitFullName = function(u) return env.UnitName(u), "Realm" end
	env.UnitExists = function(u) return env.UnitName(u) ~= nil end
	env.UnitInParty = function(u) return u ~= "player" and env.UnitExists(u) end
	env.UnitIsGroupLeader = function(u) return groups[name] ~= nil and groups[name][1] == env.UnitName(u) end
	env.IsInGroup = function() return groups[name] ~= nil end
	env.GetNumGroupMembers = function() return groups[name] and #groups[name] or 0 end
	env.GetNumSubgroupMembers = function() return #mates() end
	env.IsPlayerSpell = function(id) return class == "WARLOCK" or me.spells[id] == true end
	env.IsSpellKnown = env.IsPlayerSpell
	env.C_Spell = { GetSpellName = function(id) return "Portal: " .. id end }
	env.C_Item = { GetItemCount = function(id) return id == 17032 and (me.runes or 0) or 0 end }
	env.GetZoneText = function() return me.zone[1] end
	env.GetRealZoneText, env.GetSubZoneText, env.GetMinimapZoneText = env.GetZoneText, function() return me.zone[2] end, function() return me.zone[2] end
	env.C_Map = { GetBestMapForUnit = function() return me.zone[3] end, GetMapInfo = function() return nil end }
	env.GetPlayerTradeMoney, env.GetTargetTradeMoney = function() return me.puts or 0 end, function() return me.gets or 0 end

	-- the chat channels
	env.GetChannelName = function(n)
		for i, c in ipairs(me.chans) do if n == i or tostring(n):lower() == c:lower() then return i, c, 0 end end
		return 0
	end
	env.GetChannelList = function()
		local t = {}
		for i, c in ipairs(me.chans) do t[#t + 1] = i t[#t + 1] = c t[#t + 1] = false end
		return unpack(t, 1, #t)
	end
	env.JoinTemporaryChannel = function(c)
		if me.refuse and c:find(me.refuse) then return me.G.event("CHAT_MSG_CHANNEL_NOTICE", "WRONG_PASSWORD", "", "", c, "", "", 0, 0, c) end
		if env.GetChannelName(c) == 0 then
			me.chans[#me.chans + 1] = c
			env.C_Timer.After(0.3, function() me.G.event("CHAT_MSG_CHANNEL_NOTICE", "YOU_CHANGED", "", "", #me.chans .. ". " .. c, "", "", 0, #me.chans, c) end)
		end
		return 1, c
	end
	env.LeaveChannelByName = function(c) for i, n in ipairs(me.chans) do if n:lower() == tostring(c):lower() then table.remove(me.chans, i) break end end end

	-- addon messages
	env.C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, IsAddonMessagePrefixRegistered = function() return true end }
	env.C_ChatInfo.SendAddonMessage = function(prefix, text, how, to)
		assert(#text <= 255, "message too long")
		local chan = how == "CHANNEL" and me.chans[tonumber(to)] or nil
		if how == "CHANNEL" and not chan then return 7 end
		wire[#wire + 1] = { from = name, prefix = prefix, text = text, how = how, to = to, chan = chan }
		for _, p in ipairs(order) do
			local hears = how == "WHISPER" and p.name:lower() == plain(to):lower()
			-- (echo: the game sends a channel's message to its sender as well)
			if chan and (p ~= me or me.echo) then for _, c in ipairs(p.chans) do hears = hears or c == chan end end
			if hears then p.inbox[#p.inbox + 1] = { prefix, text, how, name, p.name, 0, chan and 5 or 0, chan or "" } end
		end
		return 0
	end

	-- the group
	env.C_PartyInfo = {
		InviteUnit = function(who)
			local p = players[plain(who)]
			if p and not groups[p.name] then p.invitedBy = name p.G.event("PARTY_INVITE_REQUEST", name) end
		end,
		LeaveParty = function() me.leave() end,
	}
	env.AcceptGroup = function()
		local by = me.invitedBy
		if not by then return end
		groups[by] = groups[by] or { by }
		table.insert(groups[by], name)
		groups[name], me.invitedBy = groups[by], nil
		for _, n in ipairs(groups[by]) do if players[n] then players[n].G.event("GROUP_ROSTER_UPDATE") end end
	end
	me.leave = function()
		local g = groups[name]
		if not g then return end
		for i, n in ipairs(g) do if n == name then table.remove(g, i) break end end
		groups[name] = nil
		if #g == 1 then groups[g[1]] = nil end
		for _, n in ipairs({ name, unpack(g) }) do if players[n] then players[n].G.event("GROUP_ROSTER_UPDATE") end end
	end
	me.G.event("ADDON_LOADED", addon or "WarDash") me.G.event("PLAYER_LOGIN") me.G.event("PLAYER_ENTERING_WORLD", true, false)
	return me
end
local function run(seconds)
	for _ = 1, seconds * 5 do
		for _, p in ipairs(order) do
			local mail = p.inbox
			p.inbox = {}
			for _, m in ipairs(mail) do p.G.event("CHAT_MSG_ADDON", unpack(m, 1, 8)) end
			p.G.run(0.2, 0.2)
		end
	end
end
local function trade(from, to, copper)
	from.trading, to.trading, from.puts, to.gets = to.name, from.name, copper, copper
	for _, p in ipairs({ from, to }) do p.G.event("TRADE_SHOW") p.G.event("TRADE_MONEY_CHANGED") p.G.event("PLAYER_TRADE_MONEY") p.G.event("TRADE_ACCEPT_UPDATE", 1, 1) end
	for _, p in ipairs({ from, to }) do p.G.event("TRADE_CLOSED") p.G.event("UI_INFO_MESSAGE", 1, "Trade complete.") end
	from.trading, to.trading, from.puts, to.gets = nil, nil, nil, nil
end
local function press(p, name)
	local b = p.env[name]
	if not (b and b:IsShown()) then return "not there" end
	b:Run("PreClick", "LeftButton", false)
	local macro = b._attr.macrotext
	b:Run("PostClick", "LeftButton", false)
	return macro
end
local function said(p, what) for _, t in ipairs(p.mail) do if t:find(what, 1, true) then return true end end return false end
-- the messages of one kind under a prefix
local function sent(prefix, kind, from, how)
	local n = 0
	for _, m in ipairs(wire) do
		if m.prefix == prefix and m.text:match("^(%w+)~") == kind and (not from or m.from == from) and (not how or m.how == how) then n = n + 1 end
	end
	return n
end
return { check = check, gone = gone, player = player, run = run, trade = trade, press = press, said = said, sent = sent,
	players = players, order = order, wire = wire, groups = groups, failed = function() return failed end }
