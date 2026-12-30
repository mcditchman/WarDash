-- Module: UI.Kit
-- Purpose: What every WarDash screen shares: safe calls, a driver and a ride as the screens show them, widgets in the game's own
--   style, and the few functions the engine calls on W.UI (Toast, Show, ShowDrive, IsShown, Looking, WhenMayOpen).
-- From: UI/Kit.lua of Wuber and Wyft (driverView, rideView and their helpers), the rest new in WarDash
--
local _, W = ...
local Mod = W.Module("UI.Kit", {})
local UI = {}
W.UI = UI
local ui = { filter = nil } -- ui.filter.place: the place looked for (Net.RingRider asks for that place first)
UI.state, Mod.ui = ui, ui

local function S(v) return W.Str(v) end
local function N(v) return W.Num(v) end

-- Calls another file's function if it is there; errors are reported, never raised.
local function ret(ok, ...)
	if ok then return ... end
	W.Error("UI", (...))
	return nil
end
local function call(fn, ...)
	if type(fn) ~= "function" then return nil end
	return ret(pcall(fn, ...))
end
local function now() return N(call(GetTime)) or 0 end
local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

local STATE_ORDER = { open = 1, busy = 2, paused = 3 }

local function driverView(d)
	if type(d) ~= "table" then return nil end
	local name = S(d.name)
	local key = S(d.key) or (name and W.Key(name))
	if not (name and key) then return nil end
	local x, y = N(d.x), N(d.y)
	if x and x > 1 then x = x / 1000 end
	if y and y > 1 then y = y / 1000 end
	local state = S(d.state)
	if not STATE_ORDER[state or ""] then state = "paused" end
	local team = N(d.team) -- (nil: unknown, a told row: no helpers line either way)
	if team then team = clamp(math.floor(team), 1, 3) end
	local service = S(d.service)
	local queue = N(d.queue)
	if queue then queue = clamp(math.floor(queue), 0, 40) end
	-- FEAT-01: the driver's average summon in seconds (D field 21), 10..900 or nil
	local avg = N(d.avgSummon)
	if avg and (avg < 10 or avg > 900) then avg = nil end
	-- 2.4: the driver's verified summons (D field 22), 1..99999 or nil
	local rank = N(d.rank)
	if rank and (rank < 1 or rank > 99999) then rank = nil end
	return {
		key = key, name = name, short = W.ShowName(name, "driver"), who = W.ShowName(name, "driver", "as"), dest = S(d.dest) or "Unknown",
		price = math.max(0, N(d.price) or 0), service = W.ShowService(service, name), state = state,
		team = team, seats = N(d.seats), heard = N(d.heard), mapID = N(d.mapID), x = x, y = y,
		badge = S(d.badge), queue = queue, raw = d, avgSummon = avg and math.floor(avg) or nil,
		rank = rank and math.floor(rank) or nil,
		onCall = W.Plain(d.onCall) == true or nil,
		wuberHour = W.Plain(d.wuberHour) == true or nil,
		-- the Warlock who casts, when the one riders talk to isn't one
		summoner = (S(d.summoner) and W.Key(S(d.summoner)) ~= key) and W.ShowName(S(d.summoner), "driver") or nil,
	}
end

function UI.Driver(key)
	if not key or type(W.drivers) ~= "table" then return nil end
	return driverView(W.drivers[key] or W.drivers[W.Key(key) or ""])
end

local RIDE_RANK = { requesting = 1, accepted = 2, invited = 3, ingroup = 4, summoning = 5, portal = 6, arrived = 7, paying = 8, done = 9 }
local ENDED = { done = true, declined = true, cancelled = true, timeout = true, failed = true }

local function rideView()
	local r = W.ride
	if type(r) ~= "table" then return nil end
	local v = {
		id = S(r.id) or tostring(r), driver = S(r.driver) or W.L["your driver"], driverKey = S(r.driverKey),
		dest = S(r.dest) or W.L["your destination"], price = N(r.price), state = S(r.state) or "requesting",
		wuberHour = W.Plain(r.wuberHour) == true or nil,
		at = N(r.at), eta = N(r.eta), etaAt = N(r.etaAt), stage = S(r.stage), reason = S(r.reason), unreached = W.Plain(r.unreached) == true,
		service = S(r.service) and W.ShowService(S(r.service), S(r.driver)) or nil, summonUp = W.Plain(r.summonUp) == true,
		finishing = W.Plain(r.finishing) == true,
		unheard = r.toldNoSummon ~= nil and r.toldNoSummon == r.stage, summonFailed = W.Plain(r.summonFailed) == true, grouped = W.Plain(r.grouped) == true,
		raw = r,
		position = N(r.position), saved = N(r.saved),
		-- who to pay: the summoner who cast you; who casts, when not the driver
		-- (2.7.1 W.ShowName: a name drawn is shown by it; the payee, not the short word saved with it, so one player is one number)
		payto = (S(r.payto) or S(r.payee)) and (S(r.payee) and W.ShowName(S(r.payee), "driver") or W.ShowName(S(r.payto), "driver")) or nil,
		summoner = S(r.summoner),
	}
	v.short = S(r.driver) and W.ShowName(S(r.driver), "driver") or W.Short(v.driver)
	v.who = S(r.driver) and W.ShowName(S(r.driver), "driver", "as") or v.driver -- the driver's whole name as drawn
	if v.summoner and W.Key(v.summoner) == (v.driverKey or W.Key(v.driver)) then v.summoner = nil end
	if v.summoner then v.summoner = W.ShowName(v.summoner, "driver") end
	v.rank = RIDE_RANK[v.state] or 0
	-- the summon is up and waiting to be accepted
	v.portalUp = v.state == "portal" or (v.state == "summoning" and v.summonUp)
	return v
end
UI.Ride = rideView

local function rideActive(rv)
	rv = rv or rideView()
	return rv ~= nil and not ENDED[rv.state]
end


local function onNetwork()
	if call(W.OnNetwork) ~= false then return true end
	return W.loggedIn == true and W.db ~= nil and not (type(W.net) == "table" and W.net.cantSend)
end
local function cancellable(rv) return rv and not ENDED[rv.state] and rv.rank < RIDE_RANK.arrived end

-- One line for a macro: no line breaks or pipes, at most `max` bytes.
local function macroSafe(text, max)
	text = S(text)
	if not text then return nil end
	text = text:gsub("[\r\n|]", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
	if text == "" then return nil end
	return W.Clean(text, max or 200)
end

---------------------------------------------------------------------------
-- What to pay (the fare left; WarDash adds no tip of its own)
---------------------------------------------------------------------------

function UI.PayTotal(rv)
	local price = rv and N(rv.price) or 0
	local paid = rv and type(rv.raw) == "table" and N(rv.raw.paidSoFar) or 0
	return paid > 0 and paid < price and price - paid or price
end

-- A raincheck (a free or cheaper ride the Warlock owes) on this ride: the line that says so, or nil.
function UI.RaincheckLine(rv)
	local r = rv and rv.raw
	local cover = type(r) == "table" and S(r.voucher) and N(r.voucherCover) or 0
	if cover <= 0 then return nil end
	if W.Plain(r.voucherRefused) == true then return W.L["Raincheck not taken: normal fare"] end
	if W.Plain(r.voucherTaken) ~= true then return nil end
	local shown, due = W.Money(math.min(cover, N(r.fare) or N(rv.price) or 0)), UI.PayTotal(rv)
	if due > 0 then return W.Lf("Raincheck covers %s · type %s", shown, W.Money(due)) end
	return W.Lf("Raincheck covers %s · nothing to pay", shown)
end

---------------------------------------------------------------------------
-- Messages: a chat line; what needs the player now also in the middle of the screen
---------------------------------------------------------------------------

local lastText, lastAt
function UI.Toast(text, kind)
	text = S(text)
	if not text or (text == lastText and now() - lastAt < 3) then return nil end
	lastText, lastAt = text, now()
	W.Print(text)
	if (kind == "warn" or kind == "now") and type(UIErrorsFrame) == "table" and UIErrorsFrame.AddMessage then
		pcall(UIErrorsFrame.AddMessage, UIErrorsFrame, text, 1, 0.82, 0)
	end
end
function UI.ToastShowing() return false end

-- Nothing of WarDash's opens over a fight; everything else may open at once.
function UI.MayOpen()
	if W.InCombat() then return false, "combat" end
	return true
end
function UI.WhenMayOpen(_, fn) W.AfterCombat(fn) end

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------

function Mod.button(parent, text, w, fn)
	local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	b:SetSize(w, 22)
	b:SetText(text)
	b:SetScript("OnClick", function() W.Safe("button", fn) end)
	return b
end

function Mod.text(parent, font, justify)
	local t = parent:CreateFontString(nil, "ARTWORK", font or "GameFontHighlightSmall")
	t:SetJustifyH(justify or "LEFT")
	t:SetWordWrap(false)
	return t
end

function Mod.tip(owner, title, lines)
	owner:SetScript("OnEnter", function(self)
		GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
		GameTooltip:SetText(title)
		if lines then GameTooltip:AddLine(lines, 1, 1, 1, true) end
		GameTooltip:Show()
	end)
	owner:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- generate(root) fills the menu; d.Sync(sig) redraws the closed button's words when sig changed (an open menu is left alone)
function Mod.dropdown(parent, w, generate)
	local d = CreateFrame("DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	d:SetWidth(w)
	-- Blizzard's menu lets the table behind it show through: the same menu, with a dark sheet under it
	local base = d.menuMixin or (MenuVariants and MenuVariants.GetDefaultMenuMixin and MenuVariants.GetDefaultMenuMixin())
	if type(base) == "table" and base.Generate then
		d.menuMixin = CreateFromMixins(base)
		function d.menuMixin:Generate()
			base.Generate(self)
			pcall(function()
				local sheet = self:AttachTexture()
				sheet:SetDrawLayer("BACKGROUND", -8)
				sheet:SetColorTexture(0.05, 0.04, 0.03, 1)
				sheet:SetPoint("TOPLEFT", 2, -2)
				sheet:SetPoint("BOTTOMRIGHT", -2, 2)
			end)
		end
	end
	d:SetupMenu(function(_, root) W.Safe("menu", generate, root) end)
	function d.Sync(sig)
		if d.sig == sig or (d.IsMenuOpen and d:IsMenuOpen()) then return end
		d.sig = sig
		d:GenerateMenu()
	end
	return d
end

-- Words at the right of a menu row, in columns: cols = { { words, right = px from the row's right edge }, ... }.
-- w: the width of the row, the same for the whole menu. look: "title" or "grey".
function Mod.columns(item, w, cols, look)
	if not (item and item.AddInitializer) then return end
	item:AddInitializer(function(row)
		local r, g, b = 1, 1, 1
		if look == "title" then r, g, b = 1, 0.82, 0 elseif look == "grey" then r, g, b = 0.5, 0.5, 0.5 end
		row.fontString:SetTextColor(r, g, b)
		if look == "title" then row.fontString:SetPoint("LEFT", 20, 0) end
		for _, c in ipairs(cols) do
			local t = row:AttachFontString()
			t:SetHeight(20)
			t:SetPoint("RIGHT", -c.right, 0)
			t:SetJustifyH("RIGHT")
			t:SetText(c[1])
			t:SetTextColor(r, g, b)
		end
		return w, 20
	end)
end

-- A checkbox whose words can be clicked too. c.Say(words) changes them, c.Allow(on) greys the whole of it.
function Mod.check(parent, label, tipText, set)
	local c = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
	c:SetSize(24, 24)
	c.label = Mod.text(c)
	c.label:SetPoint("LEFT", c, "RIGHT", 2, 0)
	function c.Say(words)
		if c.label:GetText() == words then return end
		c.label:SetText(words)
		c:SetHitRectInsets(0, -4 - math.ceil(c.label:GetStringWidth() or 0), 0, 0)
	end
	function c.Allow(on)
		c:SetEnabled(on)
		if on then c.label:SetTextColor(1, 1, 1) else c.label:SetTextColor(0.5, 0.5, 0.5) end
	end
	c.Say(label)
	c:SetScript("OnClick", function(self) W.Safe("checkbox", set, self:GetChecked() and true or false) end)
	if tipText then Mod.tip(c, label, tipText) end
	return c
end

-- The name of a field, its middle y below the top of the page.
function Mod.label(parent, words, x, y)
	local t = Mod.text(parent, "GameFontNormalSmall")
	t:SetPoint("LEFT", parent, "TOPLEFT", x, y)
	t:SetText(words)
	return t
end

-- The game's top tabs, standing on the edge of the window's inset: { id, words }. They choose what the page shows.
function Mod.switch(page, f, choices, pick, x)
	local s = { buttons = {} }
	page.tabPadding, page.minTabWidth = 15, 80 -- (the template reads these from its parent)
	for i, c in ipairs(choices) do
		local b = CreateFrame("Button", nil, page, "PanelTopTabButtonTemplate")
		b:SetText(c[2])
		b:SetScript("OnClick", function()
			if type(PlaySound) == "function" and SOUNDKIT and W.db and W.db.sound ~= false then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_TAB) end
			W.Safe("tab", pick, c[1])
		end)
		PanelTemplates_TabResize(b, page.tabPadding, nil, page.minTabWidth)
		if i == 1 then b:SetPoint("BOTTOMLEFT", f.Inset, "TOPLEFT", x or 64, 0) else b:SetPoint("LEFT", s.buttons[i - 1], "RIGHT", 3, 0) end
		b.id, s.buttons[i] = c[1], b
	end
	function s.Sync(id)
		for _, b in ipairs(s.buttons) do
			if b.id == id then PanelTemplates_SelectTab(b) else PanelTemplates_DeselectTab(b) end
		end
	end
	function s.SetShown(on) for _, b in ipairs(s.buttons) do b:SetShown(on) end end
	return s
end

-- A line of text: saved with Enter or by clicking elsewhere, put back with Escape. e.Sync(text) leaves it alone while it is typed in.
function Mod.edit(parent, w, save)
	local e = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
	e:SetSize(w, 20)
	e:SetAutoFocus(false)
	e:SetMaxLetters(48)
	e:SetFontObject(GameFontHighlight) -- (the template has the chat's font)
	e.saved = ""
	local function commit()
		local text = strtrim(e:GetText() or "")
		if text == e.saved then return end
		e.saved = text
		W.Safe("edit box", save, text)
	end
	e:SetScript("OnEnterPressed", function(self) commit() self:ClearFocus() end)
	e:SetScript("OnEditFocusLost", commit)
	e:SetScript("OnEscapePressed", function(self) self:SetText(self.saved) self:ClearFocus() end)
	function e.Sync(text)
		if e:HasFocus() then return end
		e.saved = text
		if e:GetText() ~= text then e:SetText(text) end
	end
	return e
end

-- Favourite Mages (portals, food and water). Kept apart from the favourite Warlocks, whom the engine asks by whisper.
function Mod.favMage(key)
	key = W.Key(key)
	return key ~= nil and type(W.db.favMages) == "table" and W.db.favMages[key] == true
end
function Mod.toggleMage(key)
	key = W.Key(key)
	if not key then return end
	if type(W.db.favMages) ~= "table" then W.db.favMages = {} end
	W.db.favMages[key] = not W.db.favMages[key] or nil
	W.Fire("SETTINGS", "favMages")
end

function Mod.money(copper) return copper <= 0 and W.L["Free"] or W.MoneyIcons(copper) end

Mod.S, Mod.N, Mod.call, Mod.now, Mod.macroSafe = S, N, call, now, macroSafe
Mod.onNetwork, Mod.cancellable, Mod.rideActive = onNetwork, cancellable, rideActive
