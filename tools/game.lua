-- Loads the whole addon against frames that keep their parents, places, sizes and scripts, logs in, builds the real window and
-- opens every page in the phone view, the classic view and the phone view again. Fails on any error WarDash catches (W.Error).
-- usage: lua5.1 tools/test_pages.lua [addonDir] [tocName]
local dir, toc = arg[1] or ".", arg[2] or "WarDash.toc"
local clock, combat, failed, layout = 1000, false, 0, 0
local function check(what, got, want)
	if want == nil then want = true end
	local ok = got == want
	if not ok then failed = failed + 1 end
	print((ok and "ok   " or "FAIL ") .. what .. (ok and "" or ": got " .. tostring(got) .. ", want " .. tostring(want)))
end

-- Lua 5.1 as the game has it (newer versions refuse fractions for %d)
unpack = unpack or table.unpack
table.maxn = table.maxn or function(t) local n = 0 for k in pairs(t) do if type(k) == "number" and k > n then n = k end end return n end
local fmt = string.format
string.format = function(f, ...)
	local a, n, i = { ... }, select("#", ...), 0
	for spec in f:gsub("%%%%", ""):gmatch("%%[%-+ #0]*%d*%.?%d*(%a)") do
		i = i + 1
		if (spec == "d" or spec == "x" or spec == "X" or spec == "c") and type(a[i]) == "number" then a[i] = math.floor(a[i]) end
	end
	return fmt(f, unpack(a, 1, n))
end
bit = { band = function(a, b) local r, p = 0, 1 while a > 0 and b > 0 do if a % 2 == 1 and b % 2 == 1 then r = r + p end a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2 end return r end }
bit.bxor = function(a, b) local r, p = 0, 1 while a > 0 or b > 0 do if a % 2 ~= b % 2 then r = r + p end a, b, p = math.floor(a / 2), math.floor(b / 2), p * 2 end return r end
bit.bor = function(a, b) return bit.bxor(a, b) + bit.band(a, b) end
bit.lshift = function(a, n) return a * 2 ^ n end
bit.rshift = function(a, n) return math.floor(a / 2 ^ n) end
strsplit = function(sep, s) local t = {} for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do t[#t + 1] = p end return unpack(t) end
strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
tinsert, tremove, wipe = table.insert, table.remove, function(t) for k in pairs(t) do t[k] = nil end return t end
format, floor, ceil, max, min, abs = string.format, math.floor, math.ceil, math.max, math.min, math.abs
strlower, strupper, strfind, strsub, strlen, strmatch, gsub, strbyte, strchar, strrep = string.lower, string.upper, string.find, string.sub, string.len, string.match, string.gsub, string.byte, string.char, string.rep
time, date = os.time, os.date
GetTime = function() return clock end
debugstack = function() return "" end
STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"

---------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------
local M, all = {}, {} -- (what the stand-in keeps on a frame starts with _: the addon's own fields live there too)
local FX = { TOPLEFT = { 0, 1 }, TOP = { 0.5, 1 }, TOPRIGHT = { 1, 1 }, LEFT = { 0, 0.5 }, CENTER = { 0.5, 0.5 }, RIGHT = { 1, 0.5 }, BOTTOMLEFT = { 0, 0 }, BOTTOM = { 0.5, 0 }, BOTTOMRIGHT = { 1, 0 } }
local meta = { __index = function(o, k)
	local v = M[k]
	if v ~= nil then return v end
	if type(k) == "string" and k:match("^[A-Z]%w*$") and (k:match("^[SRE]") or k:match("^[A-Z]%l+[A-Z]")) then return function() end end
end }
local function new(kind, name, parent, template)
	local o = setmetatable({ _kind = kind, _name = name, _parent = parent, _template = template, _scripts = {}, _attr = {}, _pts = {}, _shown = true, _alpha = 1, _scale = 1, _enabled = true, _level = 1, _kids = {} }, meta)
	if parent then
		o._level = (parent._level or 0) + 1
		parent._kids[#parent._kids + 1] = o
	end
	if name then _G[name] = o end
	all[#all + 1] = o
	if template == "ButtonFrameTemplate" then
		o.Inset, o.CloseButton, o.TitleText = new("Frame", nil, o), new("Button", nil, o), new("FontString", nil, o)
		o.Inset:SetPoint("TOPLEFT", 4, -60) o.Inset:SetPoint("BOTTOMRIGHT", -6, 26)
		o.SetTitle = function(self, t) self.TitleText:SetText(t) end
	elseif template == "UIPanelScrollFrameTemplate" then
		o.ScrollBar = new("Slider", nil, o)
	elseif template == "PanelTabButtonTemplate" or template == "PanelTopTabButtonTemplate" then
		o._h = 32
	elseif template == "WowStyle1DropdownTemplate" then
		o._h = 25
	end
	return o
end
local function touched() layout = layout + 1 end
-- where a region is, on the screen, y up: from its anchors, or its size and one of them
local function rect(o)
	if o._at == layout then return o._rl, o._rb, o._rr, o._rt end
	if o == UIParent then return 0, 0, 1366, 768 end
	if o._busy then return end
	o._busy = true
	local s = o:GetEffectiveScale()
	local x, y = {}, {}
	for _, p in ipairs(o._pts) do
		local l, b, r, t = rect(p[2] or o._parent or UIParent)
		if l then
			local a, c = FX[p[1]], FX[p[3]]
			x[a[1]], y[a[2]] = l + (r - l) * c[1] + p[4] * s, b + (t - b) * c[2] + p[5] * s
		end
	end
	o._busy = nil
	local function span(v, size)
		size = (size or 0) * s
		if v[0] and v[1] then return v[0], v[1] end
		if v[0] then return v[0], v[0] + size end
		if v[1] then return v[1] - size, v[1] end
		if v[0.5] then return v[0.5] - size / 2, v[0.5] + size / 2 end
	end
	local w, h = o._w, o._h
	if o._kind == "FontString" then
		w = w and w > 0 and w or o:GetStringWidth()
		local l, r = span(x, w)
		h = h and h > 0 and h or o:GetStringHeight(l and (r - l) / s)
	end
	local l, r = span(x, w)
	local b, t = span(y, h)
	if not (l and b) then return end
	o._at, o._rl, o._rb, o._rr, o._rt = layout, l, b, r, t
	return l, b, r, t
end
function M:SetPoint(p, a, b, c, d)
	local rel, rp, x, y = self._parent or UIParent, p, 0, 0
	if type(a) == "table" then rel, a, b, c, d = a, b, c, d, nil elseif type(a) == "string" and not FX[a] then rel, a, b, c = _G[a], b, c, d end
	if a == nil and type(b) == "string" then a, b, c = b, c, d end
	if type(a) == "string" then rp, x, y = a, b or 0, c or 0 else x, y = a or 0, b or 0 end
	assert(FX[p] and FX[rp], "SetPoint: bad point")
	assert(type(x) == "number" and type(y) == "number", "SetPoint: bad offset")
	assert(rel ~= self, "SetPoint: anchored to itself")
	for i = #self._pts, 1, -1 do if self._pts[i][1] == p then table.remove(self._pts, i) end end
	self._pts[#self._pts + 1] = { p, rel, rp, x, y }
	touched()
end
function M:SetAllPoints(to) self._pts = {} to = type(to) == "table" and to or self._parent self:SetPoint("TOPLEFT", to) self:SetPoint("BOTTOMRIGHT", to) end
function M:ClearAllPoints() self._pts = {} touched() end
function M:GetPoint(i) local p = self._pts[i or 1] if p then return p[1], p[2], p[3], p[4], p[5] end end
function M:GetNumPoints() return #self._pts end
function M:SetSize(w, h) self:SetWidth(w) self:SetHeight(h or w) end
function M:Resized() touched() if self._scripts.OnSizeChanged then self:Run("OnSizeChanged", self:GetWidth(), self:GetHeight()) end end
function M:SetWidth(w) assert(type(w) == "number", "SetWidth: no number") if w ~= self._w then self._w = w self:Resized() end end
function M:SetHeight(h) assert(type(h) == "number", "SetHeight: no number") if h ~= self._h then self._h = h self:Resized() end end
function M:GetWidth() local l, _, r = rect(self) return l and (r - l) / self:GetEffectiveScale() or self._w or 0 end
function M:GetHeight() local l, b, _, t = rect(self) return l and (t - b) / self:GetEffectiveScale() or self._h or 0 end
function M:GetSize() return self:GetWidth(), self:GetHeight() end
function M:GetRect() local l, b = rect(self) if l then local s = self:GetEffectiveScale() return l / s, b / s, self:GetWidth(), self:GetHeight() end end
function M:GetLeft() local l = rect(self) return l and l / self:GetEffectiveScale() end
function M:GetRight() local _, _, r = rect(self) return r and r / self:GetEffectiveScale() end
function M:GetTop() local _, _, _, t = rect(self) return t and t / self:GetEffectiveScale() end
function M:GetBottom() local _, b = rect(self) return b and b / self:GetEffectiveScale() end
function M:GetCenter() local l, b, r, t = rect(self) local s = self:GetEffectiveScale() if l then return (l + r) / 2 / s, (b + t) / 2 / s end end
function M:SetScale(s) self._scale = s touched() end
function M:GetScale() return self._scale end
function M:GetEffectiveScale() local s, o = 1, self while o do s, o = s * o._scale, o._parent end return s end
function M:SetParent(p)
	if self._parent then for i, k in ipairs(self._parent._kids) do if k == self then table.remove(self._parent._kids, i) break end end end
	self._parent = p
	if p then p._kids[#p._kids + 1] = self self._level = p._level + 1 end
	touched()
end
function M:GetParent() return self._parent end
function M:GetChildren() local t = {} for _, k in ipairs(self._kids) do if k._kind ~= "Texture" and k._kind ~= "FontString" then t[#t + 1] = k end end return unpack(t) end
function M:GetRegions() local t = {} for _, k in ipairs(self._kids) do if k._kind == "Texture" or k._kind == "FontString" then t[#t + 1] = k end end return unpack(t) end
function M:GetName() return self._name end
function M:GetObjectType() return self._kind end
function M:IsObjectType(k) return self._kind == k end
function M:IsForbidden() return false end
function M:IsProtected() return self._template == "SecureActionButtonTemplate" end
function M:SetFrameLevel(n) self._level = n end
function M:GetFrameLevel() return self._level end
function M:SetFrameStrata(s) self._strata = s end
function M:GetFrameStrata() local o = self while o do if o._strata then return o._strata end o = o._parent end return "MEDIUM" end
function M:SetScript(e, fn) self._scripts[e] = fn end
function M:GetScript(e) return self._scripts[e] end
function M:HasScript() return true end
function M:HookScript(e, fn) local was = self._scripts[e] self._scripts[e] = was and function(...) was(...) fn(...) end or fn end
function M:Run(e, ...) local fn = self._scripts[e] if fn then local ok, err = pcall(fn, self, ...) if not ok then failed = failed + 1 print("FAIL script " .. e .. " of " .. tostring(self._name or self._kind) .. ": " .. tostring(err)) end end end
local function reach(o, e) for _, k in ipairs({ unpack(o._kids) }) do if k._shown then k:Run(e) reach(k, e) end end end
local function locked(o) if combat and o:IsProtected() then error("blocked in combat: " .. tostring(o._name)) end end
function M:Show() locked(self) if not self._shown then self._shown = true if self:IsVisible() then self:Run("OnShow") reach(self, "OnShow") end end end
function M:Hide() locked(self) if self._shown then local was = self:IsVisible() self._shown = false if was then self:Run("OnHide") reach(self, "OnHide") end end end
function M:SetShown(on) if on then self:Show() else self:Hide() end end
function M:IsShown() return self._shown end
function M:IsVisible() local o = self while o do if not o._shown then return false end o = o._parent end return true end
function M:SetAlpha(a) assert(type(a) == "number", "SetAlpha: no number") self._alpha = a end
function M:GetAlpha() return self._alpha end
function M:GetEffectiveAlpha() return self._alpha end
function M:SetEnabled(on) self._enabled = on and true or false end
function M:Enable() self._enabled = true end
function M:Disable() self._enabled = false end
function M:IsEnabled() return self._enabled end
function M:Click(b) self:Run("OnClick", b or "LeftButton", false) end
function M:SetAttribute(k, v) locked(self) self._attr[k] = v end
function M:GetAttribute(k) return self._attr[k] end
function M:SetID(i) self._id = i end
function M:GetID() return self._id or 0 end
function M:RegisterEvent(e) self._ev = self._ev or {} self._ev[e] = true end
function M:UnregisterEvent(e) if self._ev then self._ev[e] = nil end end
function M:IsMouseOver() return false end
function M:IsMouseEnabled() return true end
function M:CreateTexture(n, layer, _, sub) local t = new("Texture", n, self) t._layer, t._sub = layer or "ARTWORK", sub or 0 return t end
function M:CreateMaskTexture() local t = new("Texture", nil, self) t._mask = true return t end
function M:SetDrawLayer(l, s) self._layer, self._sub = l, s or 0 end
function M:SetClipsChildren(on) self._clips = on end
function M:SetJustifyH(j) self._justify = j end
function M:CreateLine(n) return new("Texture", n, self) end
function M:CreateFontString(n, layer, font) local s = new("FontString", n, self) s._layer = layer s._font = font and { STANDARD_TEXT_FONT, 12, "" } or nil return s end
function M:SetTexture(t) self._tex = t end
function M:GetTexture() return self._tex end
function M:SetAtlas(a) self._tex = a end
function M:SetTexCoord(...) self._tc = { ... } for i = 1, #self._tc do assert(type(self._tc[i]) == "number", "SetTexCoord") end end
function M:GetTexCoord() local t = self._tc or { 0, 1, 0, 1 } return unpack(t) end
function M:SetVertexColor(...) self._vc = { ... } end
function M:GetVertexColor() return unpack(self._vc or { 1, 1, 1, 1 }) end
function M:SetColorTexture(...) self._tex, self._vc = "colour", { ... } end
CreateColor = function(r, g, b, a) return { r = r, g = g, b = b, a = a or 1 } end
function M:SetGradient(_, x, y) self._vc = { (x.r + y.r) / 2, (x.g + y.g) / 2, (x.b + y.b) / 2, (x.a + y.a) / 2 } end
function M:SetFont(file, size, flags) self._font = { file, size, flags } touched() return true end
function M:GetFont() if self._font then return unpack(self._font) end end
function M:SetFontObject() self._font = self._font or { STANDARD_TEXT_FONT, 12, "" } end
function M:SetText(t) if self._fs then self._fs:SetText(t) end if t ~= self._text then self._text = t ~= nil and tostring(t) or nil touched() end end
function M:SetFormattedText(f, ...) self:SetText(string.format(f, ...)) end
function M:GetText() return self._text end
function M:GetFontString() self._fs = self._fs or new("FontString", nil, self) return self._fs end
function M:SetTextColor(...) self._colour = { ... } end
function M:GetTextColor() return unpack(self._colour or { 1, 1, 1, 1 }) end
local function plain(s) return (s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "ii") end
function M:GetStringWidth() local w = 0 for l in (plain(self._text) .. "\n"):gmatch("(.-)\n") do w = math.max(w, #l) end return w * (self._font and self._font[2] or 12) * 0.5 end
M.GetUnboundedStringWidth = M.GetStringWidth
M.GetTextWidth = M.GetStringWidth
function M:GetStringHeight(w)
	w = w or self._w or 0
	local size, n = self._font and self._font[2] or 12, 0
	for l in (plain(self._text) .. "\n"):gmatch("(.-)\n") do n = n + (w > 0 and math.max(1, math.ceil(#l * size * 0.5 / w)) or 1) end
	return n * size * 1.2
end
function M:GetNumLines() return math.max(1, math.floor(self:GetStringHeight() / ((self._font and self._font[2] or 12) * 1.2) + 0.5)) end
function M:GetLineHeight() return (self._font and self._font[2] or 12) * 1.2 end
function M:IsTruncated() return false end
function M:SetScrollChild(c) self._child = c if #c._pts == 0 then c:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0) end end
function M:GetScrollChild() return self._child end
function M:SetVerticalScroll(v) self._scrolled = v if self._child then self._child.pts = { { "TOPLEFT", self, "TOPLEFT", 0, v } } touched() end self:Run("OnVerticalScroll", v) end
function M:GetVerticalScroll() return self._scrolled or 0 end
function M:GetHorizontalScroll() return 0 end
function M:GetVerticalScrollRange() return self._child and math.max(0, self._child:GetHeight() - self:GetHeight()) or 0 end
function M:SetMinMaxValues(a, b) self._lo, self._hi = a, b end
function M:GetMinMaxValues() return self._lo or 0, self._hi or 1 end
function M:SetValue(v) self._value = v self:Run("OnValueChanged", v) end
function M:GetValue() return self._value or 0 end
function M:SetChecked(v) self._checked = v end
function M:GetChecked() return self._checked end
function M:SetupMenu(fn) self._menu = fn end
function M:SetDefaultText(t) self._default = t end
function M:OverrideText(t) self._default = t end
function M:GenerateMenu() end
function M:Open()
	-- (the rows are built as the game builds them, so that their columns can be checked and drawn: items.frame)
	local items, tall = {}, 0
	local menu = CreateFrame("Frame", nil, UIParent)
	menu:SetPoint("CENTER")
	items.frame = menu
	local function row(it, t)
		local b = CreateFrame("Button", nil, menu)
		b:SetPoint("TOPLEFT", 0, -tall)
		tall = tall + 20
		b.fontString = b:CreateFontString()
		b.fontString:SetPoint("LEFT", it.title and 0 or 20, 0)
		b.fontString:SetText(t)
		it.row, it.cells = b, {}
		function b:AttachFontString() local s = b:CreateFontString() it.cells[#it.cells + 1] = s return s end
		return { AddInitializer = function(_, fn)
			local w, h = fn(b)
			b:SetSize(w, h) menu:SetSize(math.max(w, menu:GetWidth() or 0), tall)
		end }
	end
	self._menu(self, {
		CreateTitle = function(_, t) items.title = { text = t, title = true } return row(items.title, t) end,
		CreateRadio = function(_, t, is, pick, data)
			items[#items + 1] = { text = t, on = is(data) == true, pick = function() pick(data) end }
			return row(items[#items], t)
		end,
		CreateCheckbox = function(_, t, is, pick, data)
			items[#items + 1] = { text = t, on = is(data) == true, id = data, pick = function() pick(data) end }
			return row(items[#items], t)
		end,
		CreateButton = function(_, t, pick) items[#items + 1] = { text = t, pick = pick } end,
	})
	return items
end
-- opens a menu and takes the first choice with these words
function M:Choose(words) for _, m in ipairs(self:Open()) do if m.text:find(words, 1, true) then m.pick() return m.text end end return "no such choice" end
function M:IsMenuOpen() return false end
function M:CreateAnimationGroup() local g = new("AnimationGroup", nil, nil) g._host = self g._shown = false return g end
function M:CreateAnimation(k) local a = new(k or "Animation", nil, nil) a._host = self return a end
function M:Play() self._playing = true if self._scripts.OnFinished then clock = clock + 0 local fn = self local t = { at = clock + 1, fn = function() if fn._playing then fn._playing = false fn:Run("OnFinished", false) end end } Q[#Q + 1] = t end end
function M:Stop() self._playing = false end
function M:IsPlaying() return self._playing == true end
function M:GetProgress() return 1 end
function M:GetDuration() return 0.1 end
function M:GetSmoothProgress() return 1 end
function M:GetRegionParent() return self._host end
function M:NumLines() return 0 end
function M:GetStringShown() return true end
function M:StartMoving() end
function M:GetOwner() return nil end
function M:IsOwned() return false end
function M:HasFocus() return false end
function M:Insert(t) self:SetText((self._text or "") .. t) self:Run("OnTextChanged", false) end
function M:GetNumChildren() return select("#", self:GetChildren()) end
function M:GetNumRegions() return select("#", self:GetRegions()) end
function M:IsMovable() return true end
function M:IsToplevel() return true end
function M:IsIgnoringParentAlpha() return false end
function M:GetCursorPosition() return 0 end
function M:GetNumLetters() return #(self._text or "") end

Q = {}
C_Timer = { After = function(d, fn) Q[#Q + 1] = { at = clock + (d or 0), fn = fn } end }
C_Timer.NewTicker = function(d, fn) local t = { at = clock + d, fn = fn, every = math.max(0.05, d) } Q[#Q + 1] = t return { Cancel = function() t.dead = true end } end
C_Timer.NewTimer = function(d, fn) local t = { at = clock + d, fn = fn } Q[#Q + 1] = t return { Cancel = function() t.dead = true end } end
local function run(seconds, step)
	step = step or 0.1
	for _ = 1, math.ceil(seconds / step) do
		clock = clock + step
		local due = Q
		Q = {}
		for _, t in ipairs(due) do
			if not t.dead then
				if t.at <= clock then
					t.fn()
					if t.every then t.at = clock + t.every Q[#Q + 1] = t end
				else Q[#Q + 1] = t end
			end
		end
		for i = 1, #all do local o = all[i] if o._scripts.OnUpdate and o:IsVisible() then o:Run("OnUpdate", step) end end
	end
end

CreateFrame = function(kind, name, parent, template) return new(kind, name, parent, template) end
CreateFont = function(name) return new("Font", name) end
UIParent = new("Frame", "UIParent")
UIParent._w, UIParent._h = 1366, 768
WorldFrame, Minimap, GameTooltip = new("Frame", "WorldFrame"), new("Frame", "Minimap", UIParent), new("GameTooltip", "GameTooltip", UIParent)
Minimap:SetSize(140, 140) Minimap:SetPoint("TOPRIGHT")
DEFAULT_CHAT_FRAME = { AddMessage = function(_, t) if tostring(t):find("error") then print("  chat: " .. tostring(t)) end end }
hooksecurefunc = function(t, k, fn)
	if type(t) == "string" then t, k, fn = _G, t, k end
	local was = t[k]
	if was then t[k] = function(...) local r = { was(...) } fn(...) return unpack(r) end end
end
PanelTemplates_TabResize = function(tab, _, w) tab:SetWidth(w or #(tab._text or "") * 6 + 40) end
PanelTemplates_SelectTab, PanelTemplates_DeselectTab = function(tab) tab:Disable() end, function(tab) tab:Enable() end
PanelTemplates_SetNumTabs, PanelTemplates_SetTab = function() end, function(f, i) f.lit = i end
UISpecialFrames, SlashCmdList, StaticPopupDialogs = {}, {}, {}
RAID_CLASS_COLORS, SOUNDKIT = {}, {}
GetLocale = function() return "enUS" end
UnitName = function(u) return u == "player" and "Tester" or nil end
UnitFullName = function(u) if u == "player" then return "Tester", "Realm" end end
UnitClass = function() if CLASS == "WARLOCK" then return "Warlock", "WARLOCK", 9 end if CLASS == "WARRIOR" then return "Warrior", "WARRIOR", 1 end return "Mage", "MAGE", 8 end
UnitRace = function() return "Human", "Human", 1 end
UnitLevel = function() return 60 end
UnitGUID = function() return "Player-1-1" end
UnitExists = function(u) return u == "player" end
UnitIsUnit = function(a, b) return a == b end
UnitFactionGroup = function() return "Alliance", "Alliance" end
UnitIsDeadOrGhost, UnitOnTaxi, UnitIsConnected = function() return false end, function() return false end, function() return true end
GetRealmName, GetNormalizedRealmName = function() return "Realm" end, function() return "Realm" end
IsInGroup, IsInRaid, IsInInstance, IsInGuild = function() return false end, function() return false end, function() return false, "none" end, function() return false end
GetNumGroupMembers, GetMoney = function() return 0 end, function() return 1000000 end
InCombatLockdown = function() return combat end
GetZoneText, GetRealZoneText, GetSubZoneText, GetMinimapZoneText = function() return "Tanaris" end, function() return "Tanaris" end, function() return "Gadgetzan" end, function() return "Gadgetzan" end
GetCursorPosition, GetScreenWidth, GetScreenHeight = function() return 0, 0 end, function() return 1366 end, function() return 768 end
GetPhysicalScreenSize = function() return 1366, 768 end
GetServerTime = os.time
GetGameTime = function() return 12, 0 end
GetBuildInfo = function() return "1.60.1", "1", "", 16001 end
GetFramerate = function() return 60 end
IsShiftKeyDown, IsControlKeyDown, IsAltKeyDown, IsMouseButtonDown = function() return false end, function() return false end, function() return false end, function() return false end
IsSpellKnown, IsPlayerSpell = function() return CLASS == "WARLOCK" end, function() return CLASS == "WARLOCK" end
PlaySound, PlaySoundFile = function() end, function() end
GetCVar, GetCVarBool = function() return "1" end, function() return true end
C_AddOns = { GetAddOnMetadata = function(_, k) return k == "Version" and "1.0.3" or nil end, IsAddOnLoaded = function() return false end }
C_ChatInfo = { RegisterAddonMessagePrefix = function() return true end, SendAddonMessage = function() return 0 end }
C_Map = { GetBestMapForUnit = function() return nil end, GetMapInfo = function() return nil end }

---------------------------------------------------------------------------
-- The addon
---------------------------------------------------------------------------
WarDashDB = nil -- (a test may set WayfareDB, the saved settings from before the new name)
local W = {}
for line in io.lines(dir .. "/" .. toc) do
	local file = line:gsub("\r", ""):match("^([^#].-%.lua)$")
	if file then
		local chunk, err = loadfile(dir .. "/" .. file:gsub("\\", "/"))
		local ok = chunk ~= nil
		if chunk then ok, err = pcall(chunk, ADDON or "WarDash", W) end
		if not ok then failed = failed + 1 print("LOAD FAIL " .. file .. ": " .. tostring(err)) end
	end
end
local seen = {}
local error0 = W.Error
W.Error = function(where, err)
	local s = tostring(where) .. ": " .. tostring(err)
	if not seen[s] then seen[s] = true failed = failed + 1 print("FAIL error in " .. s) end
	return error0(where, err)
end
local function event(e, ...)
	for i = 1, #all do local o = all[i] if o._ev and o._ev[e] then o:Run("OnEvent", e, ...) end end
end
return { W = W, check = check, run = run, event = event, new = new, rect = rect, all = all, seen = seen,
	fight = function(on) combat = on end, now = function() return clock end, failures = function() return failed end }
