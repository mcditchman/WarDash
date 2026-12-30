-- Module: UI.History
-- Purpose: The History tab: the summons and portals the player took, or gave, newest first.
-- API: Mod.Rows(gave)
--
local _, W = ...
local Mod = W.Module("UI.History", { "UI.Kit", "UI.List", "UI.Window" })
local KitMod, List, Win = W.Mod("UI.Kit"), W.Mod("UI.List"), W.Mod("UI.Window")
local money = KitMod.money
local DR = W.Drive
local st = { sort = { key = "at", desc = true }, gave = false }
Mod.state = st

local function when(at)
	if not at then return "?" end
	local day, clock = date("%Y-%m-%d", at), date("%H:%M", at)
	if day == date("%Y-%m-%d") then return W.Lf("Today %s", clock) end
	if day == date("%Y-%m-%d", time() - 86400) then return W.Lf("Yesterday %s", clock) end
	return day .. " " .. clock
end

function Mod.Rows(gave)
	local out = {}
	if gave then
		-- the driver's log keeps a line per payment: "time,copper,name,place,how,price"
		local lines = type(DR.db.log) == "table" and DR.db.log.rides or {}
		for i = #lines, math.max(1, #lines - 99), -1 do
			local at, copper, name, dest = tostring(lines[i]):match("^(%d+),(%d+),([^,]*),([^,]*)")
			if at then
				out[#out + 1] = { key = tostring(i), at = tonumber(at), who = name ~= "" and W.ShowName(name, "rider", "as") or "?",
					place = dest ~= "" and W.PlaceLabel(dest) or "?", paid = tonumber(copper) }
			end
		end
	else
		for i, r in ipairs(W.db.rides) do
			out[i] = { key = tostring(i), at = r.at, who = W.ShowName(tostring(r.driver or "?"), "driver", "as"), place = W.PlaceLabel(r.dest or "?"),
				paid = not r.unpaid and r.price or nil }
		end
	end
	for i, r in ipairs(W.db.portals or {}) do
		if (r.gave == true) == (gave == true) then
			out[#out + 1] = { key = "portal" .. i, at = r.at, who = W.ShowName(tostring(r.who or "?"), gave and "rider" or "mage", "as"),
				place = W.Lf("%s (portal)", W.PlaceLabel(r.dest or "?")), paid = r.paid }
		end
	end
	return List.Sort(out, st.sort)
end

Win.Page({ id = "history", label = W.L["History"], icon = "INV_Misc_Book_09",
	build = function(page, f)
		page.kind = KitMod.switch(page, f, { { false, W.L["Trips I took"], 110 }, { true, W.L["Trips I gave"], 110 } }, function(v) st.gave = v Win.Refresh() end)
		page.list = List.Make(page, {
			{ label = W.L["Date"], w = 140, sort = "at", text = function(r) return when(r.at) end },
			{ label = W.L["Location"], w = 230, sort = "place", text = function(r) return r.place end },
			{ label = W.L["Player"], w = 184, sort = "who", text = function(r) return r.who end },
			{ label = W.L["Paid"], w = 102, sort = "paid", right = true, text = function(r) return r.paid and money(r.paid) or W.L["Not paid"] end },
		}, st.sort, { changed = Win.Refresh })
	end,
	draw = function(page)
		page.kind.Sync(st.gave == true)
		page.list.Set(Mod.Rows(st.gave), nil, st.gave and W.L["Nothing here yet. Summons and portals you give are kept here."] or W.L["Nothing here yet. Summons and portals you take are kept here."])
		if st.gave then
			local s = DR.db.stats
			local n = W.Plural(s.rides, "%d summon given", "%d summons given")
			return s.copper > 0 and W.Lf("All time: %s, %s earned.", n, W.Money(s.copper)) or W.Lf("All time: %s.", n)
		end
		local s = W.Stats()
		local n = W.Plural(s.rides, "%d summon taken", "%d summons taken")
		return s.spent > 0 and W.Lf("All time: %s, %s spent.", n, W.Money(s.spent)) or W.Lf("All time: %s.", n)
	end })
