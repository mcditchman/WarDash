-- Module: UI.History
-- Purpose: The History tab: everything the player bought or sold (summons, portals, food), newest first, filtered by side and by kind,
--   with what was spent and earned in all. A new service only needs a line in KINDS and W.AddDeal when it is done.
-- API: Mod.Rows(side, kind), Mod.Totals(kind), Mod.state
--
local _, W = ...
local Mod = W.Module("UI.History", { "UI.Kit", "UI.List", "UI.Window" })
local KitMod, List, Win = W.Mod("UI.Kit"), W.Mod("UI.List"), W.Mod("UI.Window")
local money = KitMod.money
local DR = W.Drive
local st = { sort = { key = "at", desc = true }, side = "all", kind = nil } -- side: "all", "bought", "sold"; kind: nil (all) or one of KINDS
Mod.state = st

local function when(at)
	if not at then return "?" end
	local day, clock = date("%Y-%m-%d", at), date("%H:%M", at)
	if day == date("%Y-%m-%d") then return W.Lf("Today %s", clock) end
	if day == date("%Y-%m-%d", time() - 86400) then return W.Lf("Yesterday %s", clock) end
	return day .. " " .. clock
end

local KINDS = { "summon", "portal", "food" }
local WORDS = W.LWords(function() return {
	summon = W.L["Summon"], portal = W.L["Portal"], food = W.L["Food"],
	summons = W.L["Summons"], portals = W.L["Portals"], foods = W.L["Food and water"],
} end)

-- One row per summon, portal or delivery: { at, kind, place, who, spent or earned (nil: not paid), sold }
function Mod.Rows(side, kind)
	local out = {}
	local function add(id, k, sold, at, who, role, dest, paid)
		if side == "bought" and sold or side == "sold" and not sold or kind and k ~= kind then return end
		out[#out + 1] = { key = k .. (sold and "+" or "-") .. id, at = at, k = k, kind = WORDS[k], sold = sold, who = who and who ~= "" and W.ShowName(who, role, "as") or "?",
			place = dest and dest ~= "" and W.PlaceLabel(dest) or "-", spent = not sold and paid or nil, earned = sold and paid or nil }
	end
	for i, r in ipairs(W.db.rides) do add(i, "summon", false, r.at, tostring(r.driver or ""), "driver", r.dest, not r.unpaid and (r.price or 0) or nil) end
	-- the driver's log keeps a line per payment: "time,copper,name,place,how,price"
	local lines = type(DR.db.log) == "table" and DR.db.log.rides or {}
	for i = math.max(1, #lines - 199), #lines do
		local at, copper, name, dest = tostring(lines[i]):match("^(%d+),(%d+),([^,]*),([^,]*)")
		if at then add(i, "summon", true, tonumber(at), name, "rider", dest, tonumber(copper)) end
	end
	for i, r in ipairs(W.Deals()) do add("d" .. i, r.kind, r.gave == true, r.at, r.who, r.gave and "rider" or r.kind == "summon" and "driver" or "mage", r.dest, r.paid) end
	return List.Sort(out, st.sort)
end

-- All time, not only the rows still kept: how many bought and for how much, how many sold and for how much.
function Mod.Totals(kind)
	local bought, spent, sold, earned = 0, 0, 0, 0
	for _, k in ipairs(KINDS) do
		if kind == nil or kind == k then
			local t
			if k == "summon" then
				local mine, gave, theirs = W.Stats(), DR.db.stats, W.DealTotals(k) -- (theirs: from Hitchhiker's Warlocks)
				t = { bought = mine.rides + theirs.bought, spent = mine.spent + theirs.spent, sold = gave.rides, earned = gave.copper }
			else
				t = W.DealTotals(k)
			end
			bought, spent, sold, earned = bought + t.bought, spent + t.spent, sold + t.sold, earned + t.earned
		end
	end
	return bought, spent, sold, earned
end

local function paid(r, sold, copper)
	if r.sold ~= sold then return "" end
	return copper and money(copper) or W.L["Not paid"]
end

Win.Page({ id = "history", label = W.L["History"], icon = "INV_Misc_Book_09",
	build = function(page, f)
		page.side = KitMod.switch(page, f, { { "all", W.L["All"] }, { "bought", W.L["Bought"] }, { "sold", W.L["Sold"] } }, function(v) st.side = v Win.Refresh() end)
		page.kind = KitMod.dropdown(page, 150, function(root)
			local function is(k) return st.kind == (k or nil) end
			local function pick(k) st.kind = k or nil Win.Refresh() end
			root:CreateRadio(W.L["All types"], is, pick, false)
			for _, k in ipairs(KINDS) do root:CreateRadio(WORDS[k .. "s"], is, pick, k) end
		end)
		page.kind:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, -30)
		page.list = List.Make(page, {
			{ label = W.L["Date"], w = 130, sort = "at", text = function(r) return when(r.at) end },
			{ label = W.L["Type"], w = 64, sort = "kind", text = function(r) return r.kind end },
			{ label = W.L["Location"], w = 144, sort = "place", text = function(r) return r.place end },
			{ label = W.L["Player"], w = 144, sort = "who", text = function(r) return r.who end },
			{ label = W.L["Spent"], w = 87, sort = "spent", right = true, text = function(r) return paid(r, false, r.spent) end },
			{ label = W.L["Earned"], w = 87, sort = "earned", right = true, text = function(r) return paid(r, true, r.earned) end },
		}, st.sort, { changed = Win.Refresh })
	end,
	draw = function(page)
		page.side.Sync(st.side)
		page.kind.Sync(tostring(st.kind))
		page.list.Set(Mod.Rows(st.side, st.kind), nil, (st.side ~= "all" or st.kind) and W.L["Nothing of this kind yet."]
			or W.L["Nothing here yet. Everything you buy or sell with WarDash is kept here."],
			(st.side ~= "all" or st.kind) and { W.L["Show Everything"], function() st.side, st.kind = "all", nil Win.Refresh() end } or nil)
		local bought, spent, sold, earned = Mod.Totals(st.kind)
		local out = W.Lf("Spent: %s (%d bought)", W.Money(spent), bought)
		local into = W.Lf("Earned: %s (%d sold)", W.Money(earned), sold)
		if spent == 0 then out = W.Lf("Spent: nothing (%d bought)", bought) end
		if earned == 0 then into = W.Lf("Earned: nothing (%d sold)", sold) end
		if st.side == "bought" then return W.L["All time."] .. " " .. out end
		if st.side == "sold" then return W.L["All time."] .. " " .. into end
		return W.L["All time."] .. " " .. out .. "   " .. into
	end })
