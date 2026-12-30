-- Module: Drive.Button
-- Purpose: The big button of a Warlock who is open: one click, one step (whisper, target, summon, thank, remove). A secure button on
--   the screen, never in the window: the game allows those steps only from a real click. What the step is: DR.Plan (Drive.Plan).
-- API: DR.BuildButton, DR.button, DR.SkipTarget, DR.Skip, DR.SetKey, DR.ApplyBinding, DR.Scale, DR.SetScale, DR.ResetPosition, B.Refresh, B.Clicked, B.SetShown
-- From: Drive/Button.lua of Wuber and Wyft (the clicks, the marks, the skip); its look and place are WarDash's own
--
local _, W = ...
W.Module("Drive.Button", { "Drive.Cast", "Drive.Plan" })
local CastMod, PlanMod = W.Mod("Drive.Cast"), W.Mod("Drive.Plan")
local btnDB, call, calls, isLeader, mode = CastMod.btnDB, CastMod.call, CastMod.calls, CastMod.isLeader, CastMod.mode
local now, raidTold, sorted, state, units = CastMod.now, CastMod.raidTold, CastMod.sorted, CastMod.state, CastMod.units
local hook = PlanMod.hook
local DR = W.Drive
local str = W.Str
DR.Button = DR.Button or {}
local B = DR.Button
local NAME = "WarDashDriveButton"

-- On the screen while this character drives and is open, or still has riders.
local function wanted()
	if call("Lock") ~= nil or call("Active") ~= true or btnDB().shown == false then return false end
	return call("IsOpen") == true or next(DR.customers or {}) ~= nil
end

local function paint(b, plan, combat)
	b.title:SetText(plan.title or "")
	b.sub:SetText(plan.sub or "")
	local idle = combat or plan.paused or not (plan.type or plan.lead or plan.box)
	b.title:SetTextColor(idle and 0.6 or 1, idle and 0.6 or 0.82, idle and 0.6 or 0)
	b.face:SetEnabled(not idle)
end

local function apply(b, plan)
	local was = b.applied or {}
	for _, k in ipairs({ "type", "macrotext", "clickbutton" }) do
		if was[k] ~= plan[k] then b:SetAttribute(k, plan[k]) end
	end
	b.applied = { type = plan.type, macrotext = plan.macrotext, clickbutton = plan.clickbutton }
	b.plan = plan
end

function B.Refresh()
	local b = DR.button
	if not b then return end
	-- in a fight the button cannot be changed: it says what it holds, not the new plan
	if W.InCombat() then return paint(b, b.plan or {}, true) end
	local plan = DR.Plan()
	apply(b, plan)
	paint(b, plan, false)
	b:SetShown(wanted())
end

-- A fight begins. The game locks the button a moment after this event, and whatever it held would then be repeated by every click:
-- the same whispers again, a target that may have become somebody else. So it is emptied while that is still allowed.
W.On("PLAYER_REGEN_DISABLED", function()
	local b = DR.button
	if not b or W.InCombat() then return end
	if b.moving then b.moving = nil b:StopMovingOrSizing() end
	local paused = { marks = {}, paused = true, title = W.L["Paused during combat"], sub = W.L["the button works again after the fight"] }
	apply(b, paused)
	paint(b, paused, true)
end)
W.On("PLAYER_REGEN_ENABLED", function() B.Refresh() end)

-- After a click: what the macro just did is noted.
function B.Clicked()
	local b = DR.button
	local plan = b and b.plan
	if not plan then return end
	local t = now()
	if plan.type == "macro" then
		for _, m in ipairs(plan.marks or {}) do
			if m.kind == "cast" then
				-- noted before the click (PreClick); the game's own events tell the rest (in
				-- the test addon's test mode its hook stands in for the cast the macro left out)
				if m.sim then hook("cast", m.c.name, m.c) end
			elseif m.kind == "kick" then
				m.c.kickedAt = t
				m.c.kicks = (m.c.kicks or 0) + 1
				if m.c.entry then
					m.c.entry.kickedAt = t
					m.c.entry.kicks = (m.c.entry.kicks or 0) + 1
				end
				if m.crew and DR.RemoveCrew then DR.RemoveCrew(m.c.name) end
			elseif m.kind == "oops" then
				call("Remove", m.c, "oops")
			elseif m.kind == "callsum" then
				-- the summoner was asked; in a raid the ask is their claim on the raider
				m.c.calledAt = t
				calls[m.summoner] = { name = m.c.name, at = t }
				if mode() == "raid" then call("Do", "CAST", m.c.name, m.summoner) end
			elseif m.kind == "raidsum" then
				raidTold[m.c.key or W.Key(m.c.name) or "?"] = t
			elseif m.kind == "callout" then
				call("MarkSummonCallout", m.c and m.c.name, t)
			elseif DR.MarkSent then
				DR.MarkSent(m.c, m.kind)
			end
		end
	end
	if plan.box and DR.OpenBox then DR.OpenBox(plan.box.c, plan.box.kind, plan.box.mine) end
	-- what was noted is not noted twice, should a second click come before the next plan
	b.plan = { marks = {}, color = plan.color, title = plan.title, sub = plan.sub, type = plan.type, paused = plan.paused }
	call("Changed")
end

local function preClick(self)
	-- (2.4) out of combat the plan is made afresh for this click, after one more look at what the game says about
	-- each waiting rider's summon (DR.SummonLook): a rider who got a summon this second is not cast on. In combat
	-- the button was emptied when the fight began and nothing is changed here.
	if not W.InCombat() then
		call("SummonLook")
		B.Refresh()
	end
	-- What this click is about to do is noted before the game answers: the summon it casts,
	-- and the whispers whose echo ("To Dan: ...") is watched for.
	local plan = self.plan
	if plan and plan.lead and type(plan.lead.run) == "function" then
		-- the lead handover: this click is the hardware event PromoteToLeader needs
		local fix = plan.lead
		self.plan = { marks = {}, color = plan.color, title = plan.title, sub = plan.sub }
		local ok, err = pcall(fix.run)
		if not ok then W.Error("drive lead", err) end
		return
	end
	if not plan or plan.type ~= "macro" then return end
	local told = {}
	for _, m in ipairs(plan.marks or {}) do
		if m.kind == "cast" then
			DR.castIntent = { name = m.c.name, at = now() }
		elseif m.kind ~= "kick" and m.kind ~= "callsum" and m.kind ~= "callout" then
			told[#told + 1] = m.c -- a whisper: its echo is watched (a party/raid line has none)
		end
	end
	if #told > 0 and DR.WatchEcho then DR.WatchEcho(told) end
end

-- The size of the button ("/wardash drive scale 1.5"; nil: as it was made) and its place.
function DR.Scale()
	local n = tonumber(btnDB().scale) or 1
	return n >= 0.5 and n <= 3 and n or 1
end
function DR.SetScale(n)
	btnDB().scale = n
	W.AfterCombat(function() if DR.button then DR.button:SetScale(DR.Scale()) end end)
end
local function middle(b)
	b:ClearAllPoints()
	b:SetPoint("CENTER", UIParent, "CENTER", 0, -180)
end
function DR.ResetPosition()
	btnDB().place = nil
	W.AfterCombat(function() if DR.button then middle(DR.button) end end)
end

function DR.BuildButton()
	if DR.button then return DR.button end
	if W.InCombat() then return W.AfterCombat(DR.BuildButton) end
	local b = CreateFrame("Button", NAME, UIParent, "SecureActionButtonTemplate")
	DR.button = b
	b:SetSize(290, 46)
	b:SetScale(DR.Scale())
	b:SetFrameStrata("MEDIUM")
	b:SetClampedToScreen(true)
	b:SetMovable(true)
	b:RegisterForClicks("LeftButtonUp")
	b:RegisterForDrag("LeftButton")
	-- acts when the key or the mouse button comes up, whatever the action bars are set to
	b:SetAttribute("useOnKeyDown", false)
	local p = btnDB().place
	if type(p) == "table" and type(p[1]) == "string" and type(p[2]) == "string" and tonumber(p[3]) and tonumber(p[4]) then
		b:SetPoint(p[1], UIParent, p[2], p[3], p[4])
	else
		middle(b)
	end
	-- the look: the game's red button under it, two lines of text over it
	b.face = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
	b.face:SetAllPoints()
	b.face:EnableMouse(false)
	local over = CreateFrame("Frame", nil, b)
	over:SetAllPoints()
	over:SetFrameLevel(b.face:GetFrameLevel() + 2)
	local function line(font, y)
		local t = over:CreateFontString(nil, "OVERLAY", font)
		t:SetPoint("LEFT", 10, y)
		t:SetPoint("RIGHT", -10, y)
		t:SetWordWrap(false)
		return t
	end
	b.title, b.sub = line("GameFontNormal", 7), line("GameFontHighlightSmall", -9)
	-- the rider this step is about is passed over
	b.skip = CreateFrame("Button", nil, b, "UIPanelButtonTemplate")
	b.skip:SetSize(60, 20)
	b.skip:SetPoint("TOPRIGHT", b, "BOTTOMRIGHT", 0, -1)
	b.skip:SetText(W.L["Skip"])
	b.skip:SetScript("OnClick", function() W.Safe("drive skip", DR.Skip) end)

	b:SetScript("OnDragStart", function(self)
		if W.InCombat() or btnDB().locked or not IsShiftKeyDown() then return end
		self.moving = true
		self:StartMoving()
	end)
	b:SetScript("OnDragStop", function(self)
		if not self.moving then return end
		self.moving = nil
		self:StopMovingOrSizing()
		local point, _, rel, x, y = self:GetPoint(1)
		btnDB().place = { point, rel, x, y }
	end)
	b:SetScript("PreClick", function(self, _, down)
		if down then return end
		W.Sound("click")
		W.Safe("drive click", preClick, self)
	end)
	b:SetScript("PostClick", function(_, _, down)
		if not down then W.Safe("drive click", B.Clicked) end
	end)
	b:SetScript("OnEnter", function(self)
		local plan = self.plan or {}
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:SetText(plan.title or W.L["The big button"])
		GameTooltip:AddLine(W.L["Does what it says: one click, one step."], 1, 1, 1, true)
		if plan.type == "macro" and plan.macrotext then GameTooltip:AddLine(plan.macrotext, 0.6, 0.6, 0.6, true) end
		GameTooltip:AddLine(W.L["Shift-drag to move it."], 0.1, 1, 0.1)
		GameTooltip:Show()
	end)
	b:SetScript("OnLeave", function() GameTooltip:Hide() end)
	b:Hide()
	DR.ApplyBinding()
	B.Refresh()
	return b
end

function B.SetLocked(on) btnDB().locked = on and true or nil end
function B.SetShown(on)
	btnDB().shown = on and true or false
	W.AfterCombat(B.Refresh)
end

function DR.ApplyBinding()
	W.AfterCombat(function()
		local b = DR.button
		if not b or type(ClearOverrideBindings) ~= "function" then return end
		ClearOverrideBindings(b)
		state.bindActive = call("Lock") == nil and call("Active") == true
		local key = btnDB().key
		if state.bindActive and type(key) == "string" and key ~= "" then SetOverrideBindingClick(b, true, key, NAME, "LeftButton") end
	end)
end

-- A key for the button ("F5", "SHIFT-1"), or nil to clear it.
function DR.SetKey(key)
	key = str(key)
	if key then
		key = key:upper():gsub("%s+", "")
		if key == "" or key == "NONE" or key == "ESCAPE" then key = nil end
	end
	btnDB().key = key
	DR.ApplyBinding()
	call("Changed")
	return key
end

-- The customer the next click is about, and what it would do to them.
function DR.SkipTarget()
	local b = DR.button
	local plan = (b and b.plan) or DR.Plan()
	for _, m in ipairs(plan and plan.marks or {}) do
		if m.c and m.kind ~= "kick" then return m.c, m.kind end
	end
	if plan and plan.box and plan.box.c then return plan.box.c, plan.box.kind end
	-- otherwise the next one waiting who has not been summoned yet (AUD-93: sell mode only; a raid
	-- console has its own queue, and a leftover sell customer is not on it)
	if mode() == "raid" then return nil end
	for _, c in ipairs(sorted()) do
		local s = c.state
		if s == "queued" or s == "invited" or s == "joined" or (s == "lead" and (c.wantsPrice or c.busy)) then return c, s end
	end
	return nil
end

function DR.Skip(block)
	local c, kind = DR.SkipTarget()
	if not c then return nil end
	if kind == "refuse" or kind == "moved" or kind == "mailpay" or (type(DR.refusals) == "table" and DR.refusals[c.key] == c)
		or (type(DR.moved) == "table" and DR.moved[c.key] == c) then
		c.told = true -- a blocked player (or one dropped for a place we left; or a rider who left owing, Drive.Mail): just not answered
		call("Changed")
		return c
	end
	if mode() == "raid" then
		-- a raider: off the raid queue (raids have no blocklist)
		call("RaidDrop", c.name, "skip")
		W.Print(W.Lf("%s is off the raid's summon list.", W.ShowName(c.name, "rider", "as")))
		call("Changed")
		return c
	end
	if block then
		call("Blacklist", c.name, "skipped and blocked by hand")
		W.Print(W.Lf("%s is skipped and blocked.", W.ShowName(c.name, "rider", "as")))
	else
		call("Do", "DROP", c.name)
		if units()[c.key] and isLeader() then W.Print(W.Lf("%s is skipped. They are still in the group: right-click their portrait to remove them.", W.ShowName(c.name, "rider", "as")))
		else W.Print(W.Lf("%s is skipped.", W.ShowName(c.name, "rider", "as"))) end
	end
	call("Changed")
	return c
end

W.OnLogin(function() DR.BuildButton() end)
W.Listen("DRIVE", function() B.Refresh() end)
-- joining or leaving a crew, or another addon taking over, turns the engine on or off here: the key follows
local function roleChanged()
	B.Refresh()
	if DR.button and state.bindActive ~= (call("Lock") == nil and call("Active") == true) then DR.ApplyBinding() end
end
W.Listen("DRIVE_CREW", roleChanged)
W.Listen("PROVIDER", roleChanged)
