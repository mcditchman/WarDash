-- Module: UI.List
-- Purpose: A sorted table in the style of the game's Who list: column headers that sort, a scroll frame, and only as many rows as fit.
-- API: Mod.Sort(rows, sort), Mod.Make(parent, cols, sort, opts), list.Set(rows, selected key, words when empty, offer)
--   a column: { label, w, sort, text(row), tip, right (numbers stand at the right) }, or
--   { star = fn(row), w }: a star that is lit when row.fav, and a click on it calls fn. Rows with fav stand above the others.
--   offer { label, fn }: a button under those words
--
local _, W = ...
local Mod = W.Module("UI.List", { "UI.Kit" })
local KitMod = W.Mod("UI.Kit")
local text, tip = KitMod.text, KitMod.tip
local ROW_H = 20
local STAR = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_1"

-- Favourites first, whatever the table is sorted by. Then by row[key]; a row without that value is last either way. Equal: cheaper, then open, then the shorter queue, then
-- W.TieRank (no name is first for everybody).
function Mod.Sort(rows, sort)
	local key, desc = sort.key, sort.desc
	table.sort(rows, function(a, b)
		if (a.fav == true) ~= (b.fav == true) then return a.fav == true end
		local va, vb = a[key], b[key]
		if va ~= vb then
			if va == nil then return false end
			if vb == nil then return true end
			if desc then return va > vb end
			return va < vb
		end
		if a.price and b.price and a.price ~= b.price then return a.price < b.price end
		if a.order and b.order and a.order ~= b.order then return a.order < b.order end
		if a.tie and b.tie and a.tie ~= b.tie then return a.tie < b.tie end
		return a.key < b.key
	end)
	return rows
end

-- A column header as in the Who list; a click sorts by it, a second one turns it round.
local function header(parent, col, sort, x, changed)
	local h = CreateFrame("Button", nil, parent)
	h:SetSize(col.w, 22)
	h:SetPoint("TOPLEFT", x, 0)
	local function piece(l, r, w)
		local t = h:CreateTexture(nil, "BACKGROUND")
		t:SetTexture("Interface\\FriendsFrame\\WhoFrame-ColumnTabs")
		t:SetTexCoord(l, r, 0, 0.75)
		t:SetSize(w, 22)
		return t
	end
	local a, b, c = piece(0, 0.078125, 5), piece(0.078125, 0.90625, col.w - 9), piece(0.90625, 0.96875, 4)
	a:SetPoint("LEFT")
	b:SetPoint("LEFT", a, "RIGHT")
	c:SetPoint("LEFT", b, "RIGHT")
	if col.star then
		local s = h:CreateTexture(nil, "ARTWORK")
		s:SetTexture(STAR)
		s:SetSize(12, 12)
		s:SetPoint("CENTER")
		tip(h, W.L["Favourites"], W.L["Click a star to keep that player at the top of the list."])
		function h.Sync() end
		function h.Widen() end
		return h
	end
	h:SetHighlightTexture("Interface\\PaperDollInfoFrame\\UI-Character-Tab-Highlight", "ADD")
	local t = text(h, "GameFontHighlightSmall")
	t:SetPoint(col.right and "RIGHT" or "LEFT", col.right and -8 or 8, 0)
	t:SetText(col.label)
	h.arrow = h:CreateTexture(nil, "OVERLAY")
	h.arrow:SetTexture("Interface\\Buttons\\UI-SortArrow")
	h.arrow:SetSize(9, 8)
	h.arrow:SetPoint(col.right and "RIGHT" or "LEFT", t, col.right and "LEFT" or "RIGHT", col.right and -3 or 3, 0)
	function h.Widen(by)
		h:SetWidth(col.w + by)
		b:SetWidth(col.w - 9 + by)
	end
	h:SetScript("OnClick", function()
		local desc = false
		if sort.key == col.sort then desc = not sort.desc end
		sort.key, sort.desc = col.sort, desc
		changed()
	end)
	if col.tip then tip(h, col.label, col.tip) end
	function h.Sync()
		h.arrow:SetShown(sort.key == col.sort)
		if sort.desc then h.arrow:SetTexCoord(0, 0.5625, 0, 1) else h.arrow:SetTexCoord(0, 0.5625, 1, 0) end -- (the picture points down)
	end
	return h
end

-- A table: headers, a scroll frame and only as many row buttons as fit.
-- An item with head = true is a section's title: gold, and not to be clicked.
-- opts: pick(item, mouseButton) a row was clicked, hover(row, item) its tooltip, changed() draw again
function Mod.Make(parent, cols, sort, opts)
	local pick, hover, changed = opts.pick, opts.hover, opts.changed
	local list = { rows = {}, data = {}, heads = {}, spare = 0 }
	local x = 0
	for i, col in ipairs(cols) do
		list.heads[i] = header(parent, col, sort, x, changed)
		col.x, x = x, x + col.w
	end
	local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
	scroll:SetPoint("TOPLEFT", 0, -24)
	scroll:SetPoint("BOTTOMRIGHT", -26, 0)
	scroll.scrollBarHideable = 1
	local body = CreateFrame("Frame", nil, scroll)
	body:SetSize(x, ROW_H)
	scroll:SetScrollChild(body)
	list.empty = text(parent, "GameFontDisable", "CENTER")
	list.empty:SetWordWrap(true)
	list.empty:SetPoint("CENTER", scroll, "CENTER", 0, 14)
	list.empty:SetWidth(math.min(420, x))
	list.offer = KitMod.button(parent, "", 170, function() if list.offer.fn then list.offer.fn() end end)
	list.offer:SetPoint("TOP", list.empty, "BOTTOM", 0, -12)
	list.offer:SetFrameLevel(scroll:GetFrameLevel() + 5)
	list.offer:Hide()

	-- without a scroll bar the table takes its room: the last column gets it
	local function widen(bar)
		local by = math.max(0, math.floor((parent:GetWidth() or 0) - x - (bar and 26 or 0)))
		if by == list.spare and bar == list.bar then return end
		list.spare, list.bar = by, bar
		scroll:SetPoint("BOTTOMRIGHT", bar and -26 or 0, 0)
		if scroll.ScrollBar then scroll.ScrollBar:SetShown(bar) end
		list.heads[#cols].Widen(by)
		body:SetWidth(x + by)
		for _, r in ipairs(list.rows) do r.Widen(by) end
	end

	-- a dim star that lights up for a favourite
	local function star(r, col)
		local s = CreateFrame("Button", nil, r)
		s:SetSize(col.w, ROW_H)
		s:SetPoint("LEFT", col.x, 0)
		s.icon = s:CreateTexture(nil, "ARTWORK")
		s.icon:SetTexture(STAR)
		s.icon:SetSize(14, 14)
		s.icon:SetPoint("CENTER")
		function s.Sync(over)
			local fav = r.item ~= nil and r.item.fav == true
			s.icon:SetDesaturated(not fav)
			s.icon:SetAlpha(fav and 1 or over and 0.8 or 0.25)
		end
		s:SetScript("OnClick", function()
			if not r.item then return end
			W.Safe("star", col.star, r.item)
			GameTooltip:Hide()
			changed()
		end)
		s:SetScript("OnEnter", function()
			s.Sync(true)
			GameTooltip:SetOwner(s, "ANCHOR_RIGHT")
			GameTooltip:SetText(r.item and r.item.fav and W.L["Remove from favourites"] or W.L["Add to favourites"])
			GameTooltip:Show()
		end)
		s:SetScript("OnLeave", function() s.Sync(false) GameTooltip:Hide() end)
		return s
	end

	local function row(i)
		local r = list.rows[i]
		if r then return r end
		r = CreateFrame("Button", nil, body)
		r:SetSize(x, ROW_H)
		r.stripe = r:CreateTexture(nil, "BACKGROUND")
		r.stripe:SetAllPoints()
		r.stripe:SetColorTexture(1, 1, 1, 0.04)
		r.on = r:CreateTexture(nil, "BORDER")
		r.on:SetAllPoints()
		r.on:SetTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight")
		r.on:SetBlendMode("ADD")
		r.on:SetVertexColor(1, 0.82, 0)
		r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
		r.cells = {}
		for c, col in ipairs(cols) do
			if col.star then
				r.cells[c] = star(r, col)
			else
				local t = text(r, nil, col.right and "RIGHT")
				t:SetPoint("LEFT", col.x + 8, 0)
				t:SetWidth(col.w - (col.right and 16 or 12))
				r.cells[c] = t
			end
		end
		function r.Widen(by)
			local col = cols[#cols]
			r:SetWidth(x + by)
			r.cells[#cols]:SetWidth(col.w - (col.right and 16 or 12) + by)
		end
		r.Widen(list.spare)
		if pick then
			r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
			r:SetScript("OnClick", function(self, mouse)
				if not self.item then return end
				W.Safe("row", pick, self.item, mouse)
				changed()
			end)
		end
		if hover then
			r:SetScript("OnEnter", function(self) if self.item then W.Safe("tip", hover, self, self.item) end end)
			r:SetScript("OnLeave", function() GameTooltip:Hide() end)
		end
		list.rows[i] = r
		return r
	end

	function list.Draw()
		local offset = math.floor((scroll:GetVerticalScroll() or 0) / ROW_H)
		local fit = math.ceil((scroll:GetHeight() or 0) / ROW_H) + 1
		for i = 1, math.max(fit, #list.rows) do
			local item = i <= fit and list.data[offset + i] or nil
			local r = item and row(i) or list.rows[i]
			if r then
				r.item = item
				r:SetShown(item ~= nil)
			end
			if item then
				r:ClearAllPoints()
				r:SetPoint("TOPLEFT", 0, -(offset + i - 1) * ROW_H)
				r.stripe:SetShown((offset + i) % 2 == 0)
				r.on:SetShown(item.key == list.selected and not item.head)
				r:EnableMouse(not item.head)
				local grey = item.grey
				for c, col in ipairs(cols) do
					local cell = r.cells[c]
					if col.star then
						cell.Sync(cell:IsMouseOver())
					else
						cell:SetText(col.text(item))
						if item.head then cell:SetTextColor(1, 0.82, 0) elseif grey then cell:SetTextColor(0.6, 0.6, 0.6) else cell:SetTextColor(1, 1, 1) end
					end
				end
			end
		end
	end
	function list.Set(data, selected, emptyText, offer)
		list.data, list.selected = data, selected
		local h = math.max(1, #data * ROW_H)
		body:SetHeight(h)
		widen(h > (scroll:GetHeight() or 0) + 1)
		local most = math.max(0, h - (scroll:GetHeight() or 0))
		if (scroll:GetVerticalScroll() or 0) > most then scroll:SetVerticalScroll(most) end
		list.empty:SetText(#data == 0 and emptyText or "")
		offer = #data == 0 and offer or nil
		list.offer.fn = offer and offer[2]
		if offer then list.offer:SetText(offer[1]) end
		list.offer:SetShown(offer ~= nil)
		for _, hd in ipairs(list.heads) do hd.Sync() end
		list.Draw()
	end
	scroll:HookScript("OnVerticalScroll", function() W.Safe("scroll", list.Draw) end)
	return list
end

