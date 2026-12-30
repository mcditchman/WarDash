-- Module: Net.Adverts
-- Purpose: Where the player's adverts go: yell, say and the chat channels they tick, one after the other. Nothing is posted from here: a
--   plan is one line for a secure button, which needs a real click each time.
-- API (W.Adverts): List() -> { id, label, on, here, cmd, name }, Set(id, on), Next(), Plan(text) -> plan or nil, why, Posted(plan)
-- Kept: W.db.adPlaces { [id] = true }
--
local _, W = ...
W.Module("Net.Adverts", { "Net.Base", "Net.Outreach" })
local Base = W.Mod("Net.Base")
local A = {}
W.Adverts = A

local ORDER = { "yell", "say", "general", "trade", "services", "lookingforgroup" }
local LABEL = W.LWords(function() return {
	yell = W.L["Yell"], say = W.L["Say"], general = W.L["General"], trade = W.L["Trade"], services = W.L["Services"], lookingforgroup = W.L["LFG"],
} end)
local CMD = { yell = "/y", say = "/s" }
local DEFAULT = { trade = true, services = true, lookingforgroup = true }
local NEVER = { localdefense = true, worlddefense = true }
local MAX = 255 -- bytes a macro may have
local last -- the id posted to last

local function ticked() return type(W.db.adPlaces) == "table" and W.db.adPlaces or DEFAULT end

-- The chat channels this character is in: { [id] = { index, name } }, and the ids of those the game doesn't make itself.
local function joined()
	local found, own = {}, {}
	if type(GetChannelList) ~= "function" then return found, own end
	local list = { pcall(GetChannelList) }
	for i = 2, list[1] and #list or 0, 3 do
		local index, name, off = W.Num(W.Plain(list[i])), W.Str(W.Plain(list[i + 1])), W.Plain(list[i + 2])
		if index and name and off ~= true and not Base.isOurChannel(name) then
			local id = W.ChannelBase(name)
			if not (id and (LABEL[id] or NEVER[id])) then id = "#" .. name:lower() own[#own + 1] = id end
			if not NEVER[id] and not found[id] then found[id] = { index = index, name = name } end
		end
	end
	return found, own
end
-- (the game lets nobody post in Services outside a capital)
local function inCapital()
	local ok, _, place = pcall(W.DestHere)
	return ok and type(place) == "table" and place.kind == "city"
end

function A.List()
	local on, out, seen = ticked(), {}, {}
	local found, own = joined()
	local function add(id)
		if seen[id] then return end
		seen[id] = true
		local c = found[id]
		local here = CMD[id] ~= nil or c ~= nil and (id ~= "services" or inCapital())
		out[#out + 1] = { id = id, label = LABEL[id] or c and c.name or id:sub(2), on = on[id] == true, here = here,
			cmd = CMD[id] or c and "/" .. c.index or nil, name = c and c.name or id }
	end
	for _, id in ipairs(ORDER) do add(id) end
	table.sort(own)
	for _, id in ipairs(own) do add(id) end
	-- (one that was ticked and left stays in the list, so that it can be unticked)
	local gone = {}
	for id in pairs(on) do if type(id) == "string" and id:sub(1, 1) == "#" then gone[#gone + 1] = id end end
	table.sort(gone)
	for _, id in ipairs(gone) do add(id) end
	return out
end

function A.Set(id, on)
	local t = {}
	for k, v in pairs(ticked()) do t[k] = v end
	t[id] = on and true or nil
	W.db.adPlaces = t
	W.Fire("SETTINGS", "adPlaces")
end

-- The place the next click posts to: the first ticked one after the last, that can be posted to from here. Else nil and why: "none"
-- (nothing ticked) or "channel" (none of them is here).
function A.Next()
	local list, from, any = A.List(), 0, false
	for i, p in ipairs(list) do if p.id == last then from = i end end
	for n = 1, #list do
		local p = list[(from + n - 1) % #list + 1]
		if p.on then
			any = true
			if p.here then return p end
		end
	end
	return nil, any and "channel" or "none"
end

function A.Plan(text)
	if W.InCombat() then return nil, "combat" end
	local p, why = A.Next()
	if not p then return nil, why end
	text = W.Str(text)
	if not text or text == "" or text:find("[|\r\n]") then return nil, "text" end
	local macro = p.cmd .. " " .. text
	if #macro > MAX then return nil, "text" end
	return { macro = macro, text = text, channel = p.name, id = p.id, label = p.label }
end

-- The secure button posted this plan's line.
function A.Posted(plan)
	last = plan.id
	W.net.advertsPosted = (W.net.advertsPosted or 0) + 1
	W.Fire("ADVERT", "posted", plan.channel, plan.text)
end
