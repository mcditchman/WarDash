-- Module: UI.Window
-- Purpose: The one WarDash window: a standard Blizzard frame with bottom tabs. Each tab is a page of its own file (UI.Travel,
--   UI.Provisions, UI.Services, UI.History, UI.Settings), added with Mod.Page. Also what the engine asks of W.UI: Show, ShowDrive,
--   IsShown, Looking.
-- API: Mod.Page(def), Mod.Show(id), Mod.Toggle(show), Mod.Refresh(), Mod.Dirty(), Mod.note(text), Mod.Bar(buttons)
--   def: { id, label, icon, build(page, f), draw(page) -> status line, open() (the tab was opened) }
-- Every page: what it shows is chosen top left, its own buttons are top right, and the bottom bar holds the status line and what can
--   be done with the picked row.
--
local _, W = ...
local Mod = W.Module("UI.Window", { "UI.Kit", "UI.Secure" })
local KitMod, SecureMod = W.Mod("UI.Kit"), W.Mod("UI.Secure")
local UI = W.UI
local text, now = KitMod.text, KitMod.now

local WIN_W, WIN_H = 700, 480
local NOTE_TIME = 8 -- s an answer to a click stays on the status line
local defs, bars, st = {}, {}, { tab = "travel", dirty = true }
Mod.state = st
local f

function Mod.Page(def) defs[#defs + 1] = def end
function Mod.Dirty() st.dirty = true end
-- Buttons for the bottom bar, the first one at the right. Those that are shown stand side by side; the status line gets the rest.
function Mod.Bar(buttons) bars[#bars + 1] = buttons end
function Mod.note(line) st.note, st.noteTill, st.dirty = line, now() + NOTE_TIME, true end

local function current()
	for i, d in ipairs(defs) do if d.id == st.tab then return d, f.pages[i], i end end
end

local function sound(kit)
	if W.db and W.db.sound ~= false and type(PlaySound) == "function" and SOUNDKIT and SOUNDKIT[kit] then PlaySound(SOUNDKIT[kit]) end
end

local function build()
	f = CreateFrame("Frame", "WarDashFrame", UIParent, "ButtonFrameTemplate")
	Mod.frame = f
	f:Hide()
	f:SetSize(WIN_W, WIN_H)
	f:SetFrameStrata("HIGH")
	f:SetToplevel(true)
	f:SetClampedToScreen(true)
	f:EnableMouse(true)
	f:SetMovable(true)
	f:RegisterForDrag("LeftButton")
	f:SetScript("OnDragStart", f.StartMoving)
	f:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		W.db.windowPos = { point, rel, x, y }
	end)
	local p = W.db.windowPos
	if type(p) == "table" and type(p[1]) == "string" and type(p[2]) == "string" and tonumber(p[3]) and tonumber(p[4]) then
		f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		f:SetPoint("CENTER")
	end
	f:SetTitle("WarDash")
	f.Inset:ClearAllPoints()
	f.Inset:SetPoint("TOPLEFT", 4, -60)
	f.Inset:SetPoint("BOTTOMRIGHT", -6, 32)
	UISpecialFrames[#UISpecialFrames + 1] = "WarDashFrame" -- Escape closes it

	f.status = text(f, "GameFontHighlightSmall")
	f.status:SetWordWrap(true)
	f.status:SetJustifyV("MIDDLE")
	f.status:SetHeight(26) -- (two lines)
	f.status:SetPoint("LEFT", f, "BOTTOMLEFT", 12, 17)

	f.pages, f.tabs = {}, {}
	for i, d in ipairs(defs) do
		local page = CreateFrame("Frame", nil, f)
		page:SetPoint("TOPLEFT", f.Inset, "TOPLEFT", 4, -4)
		page:SetPoint("BOTTOMRIGHT", f.Inset, "BOTTOMRIGHT", -4, 4)
		page:SetFrameLevel(f.Inset:GetFrameLevel() + 2)
		page:Hide()
		f.pages[i] = page
		W.Safe("page " .. d.id, d.build, page, f)

		local tab = CreateFrame("Button", "WarDashFrameTab" .. i, f, "PanelTabButtonTemplate")
		tab:SetID(i)
		tab:SetText(d.label)
		tab:SetScript("OnClick", function() W.Safe("tab", Mod.Show, d.id) end)
		PanelTemplates_TabResize(tab, 0)
		if i == 1 then tab:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 8, 2) else tab:SetPoint("LEFT", f.tabs[i - 1], "RIGHT", 3, 0) end
		f.tabs[i] = tab
	end
	f.Tabs = f.tabs
	PanelTemplates_SetNumTabs(f, #f.tabs)

	f:SetScript("OnShow", function()
		if W.FindLog then W.FindLog.Window(true) end
		sound("IG_CHARACTER_INFO_OPEN")
	end)
	f:SetScript("OnHide", function()
		if W.FindLog then W.FindLog.Window(false) end
		sound("IG_CHARACTER_INFO_CLOSE")
		W.Safe("secure buttons", SecureMod.SyncCovers)
	end)
	local since = 0
	f:SetScript("OnUpdate", function(_, dt)
		since = since + dt
		if since >= (st.dirty and 0.25 or 1) then
			since = 0
			W.Safe("window", Mod.Refresh)
		end
	end)
end

function Mod.IsShown() return f ~= nil and f:IsShown() == true end

local function layBar()
	local last, used = nil, 0
	for _, bar in ipairs(bars) do
		for _, b in ipairs(bar) do
			if b:IsVisible() then
				b:ClearAllPoints()
				if last then b:SetPoint("RIGHT", last, "LEFT", -4, 0) else b:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 6) end
				last, used = b, used + b:GetWidth() + 4
			end
		end
	end
	f.status:SetWidth(WIN_W - 24 - (last and used + 8 or 0))
end

function Mod.Refresh()
	st.dirty = false
	if not Mod.IsShown() then return end
	local d, page = current()
	local line = d.draw(page)
	if st.note and now() >= st.noteTill then st.note = nil end
	f.status:SetText(st.note or line or "")
	if st.note then f.status:SetTextColor(1, 0.82, 0) else f.status:SetTextColor(1, 1, 1) end
	layBar()
	SecureMod.SyncCovers()
end

-- The window in front, on a tab (nil: the one it was closed on).
function Mod.Show(id)
	if not f then build() end
	local was = st.tab
	st.tab = id or st.tab
	if st.tab ~= was then st.note = nil end
	for i, d in ipairs(defs) do f.pages[i]:SetShown(d.id == st.tab) end
	local d, _, i = current()
	PanelTemplates_SetTab(f, i)
	if f.SetPortraitToAsset then f:SetPortraitToAsset("Interface\\Icons\\" .. d.icon) end
	f:Show()
	f:Raise()
	if d.open then W.Safe("tab " .. d.id, d.open) end
	Mod.Refresh()
end

function Mod.Toggle(show)
	if show == nil then show = not Mod.IsShown() end
	if show then Mod.Show() elseif f then f:Hide() end
end

---------------------------------------------------------------------------
-- What the engine calls
---------------------------------------------------------------------------

UI.IsShown, UI.Looking = Mod.IsShown, Mod.IsShown
-- UI.Show(screen, arg): "confirm" with a Warlock's key or "portals" with a Mage's ([Book] in chat); anything else is a tab
local TAB = { drive = "services", settings = "settings", trips = "history" }
function UI.Show(screen, arg)
	if screen == "confirm" and arg then return W.Mod("UI.Travel").ShowDriver(arg) end
	if screen == "portals" and arg then return W.Mod("UI.Travel").ShowMage(arg) end
	Mod.Show(TAB[screen] or "travel")
end
function UI.ShowDrive() Mod.Show("services") return true end
UI.Refresh = Mod.Dirty

for _, ev in ipairs({ "DRIVERS", "RIDE", "EATS", "SETTINGS", "NETWORK", "DRIVE", "DRIVE_CREW", "DRIVE_STATE", "ADVERT", "PORTALS", "OWN_NETWORK" }) do W.Listen(ev, Mod.Dirty) end
W.Listen("SECURE_REFUSED", Mod.Refresh) -- (why not is on the status line at once)
W.On("PLAYER_REGEN_ENABLED", Mod.Dirty)
