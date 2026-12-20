--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/StanceBar.lua
	Purpose:
		The stance / shapeshift bar. Stances are not action slots, so we
		reuse Blizzard's stance buttons: reparent them onto our own bar, skin them,
		and re-lay the row whenever the available forms change.

		The stock controller is switched off with the rest of the stock bars (see
		DisableBlizzard.lua) apart from the form count event, which keeps the stock
		bar's own count right for the cooldown redraws it still does. This file
		shows only the buttons for forms that exist, and keeps each icon, active
		mark and usable tint current from the form events.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local _G = _G
local InCombatLockdown = InCombatLockdown
local GetNumShapeshiftForms = GetNumShapeshiftForms
local GetShapeshiftFormInfo = GetShapeshiftFormInfo
local GetBindingKey = GetBindingKey
local GetBindingText = GetBindingText

local NUM_STANCE_SLOTS = 10

-- Re-lay the visible stance buttons into our grid. Out of combat only, since it
-- moves protected buttons.
function Module:LayoutStanceBar()
	local bar = self.bars.StanceBar
	if not bar or InCombatLockdown() then
		return
	end
	-- The footprint changes with the number of forms, so the mover follows it.
	self:LayoutAuxGrid(bar, C.ActionBar.StanceBar, GetNumShapeshiftForms() or 0)
end

-- Icon, active mark and tint for each form. Plain texture and colour calls only,
-- so it is safe in combat. The cooldown swipe is left to the stock bar, which
-- redraws it on UPDATE_SHAPESHIFT_COOLDOWN. Setting a cooldown from here would be
-- an addon call on a protected cooldown frame, which 12.1.5 no longer allows.
function Module:UpdateStanceState()
	local bar = self.bars and self.bars.StanceBar
	if not bar then
		return
	end
	local count = GetNumShapeshiftForms() or 0
	for index, button in ipairs(bar.buttons) do
		if index <= count then
			local texture, isActive, isCastable = GetShapeshiftFormInfo(index)
			button.icon:SetTexture(texture)
			button:SetChecked(isActive and true or false)
			if isCastable then
				button.icon:SetVertexColor(1, 1, 1)
			else
				button.icon:SetVertexColor(0.4, 0.4, 0.4)
			end
		end
	end
end

-- The first key bound to each stance, shortened by the hotkey hook. The game never
-- writes these on its own stance buttons.
local function UpdateHotKeys(bar)
	for index, button in ipairs(bar.buttons) do
		if button.HotKey then
			local key = GetBindingKey("SHAPESHIFTBUTTON" .. index)
			button.HotKey:SetText(key and GetBindingText(key, true) or "")
		end
	end
end

-- Show a button for every form and hide the rest. The stock layout code decides
-- visibility from the statehidden attribute, so that is set as well, otherwise it
-- would put the spare buttons back. Protected frames, so out of combat only.
function Module:UpdateStanceButtons()
	local bar = self.bars and self.bars.StanceBar
	if not bar or InCombatLockdown() then
		return
	end
	local count = GetNumShapeshiftForms() or 0
	for index, button in ipairs(bar.buttons) do
		local wanted = index <= count
		button:SetAttribute("statehidden", (not wanted) or nil)
		button:SetShown(wanted)
	end
end

function Module:CreateStanceBar()
	local cfg = C.ActionBar.StanceBar
	if not cfg or not cfg.Enable then
		return
	end
	-- The bar is always built, even when the class has no forms yet. Druids,
	-- warriors, and the like learn forms as they level, and the count can read
	-- zero at login before it settles, so bailing here would leave them without
	-- a stance bar for the rest of the session. Visibility is driven live from
	-- the form count in UpdateStanceVisibility instead.

	local bar = CreateFrame("Frame", "KKUI_StanceBar", UIParent, "SecureHandlerStateTemplate")
	bar.key = "StanceBar"
	bar.buttons = {}

	for i = 1, NUM_STANCE_SLOTS do
		local button = _G["StanceButton" .. i]
		if button then
			button:SetParent(bar)
			self:StyleAuxButton(button)
			bar.buttons[i] = button
		end
	end

	self.bars.StanceBar = bar

	self:LayoutStanceBar()
	self:ApplyAuxHotKeys(bar, cfg)
	self:SetupFade(bar, cfg)

	-- Size first so the mover box matches, with a sane fallback when the class
	-- has no forms yet at login.
	local w = bar:GetWidth()
	local h = bar:GetHeight()
	if not w or w <= 0 then
		w, h = cfg.Size, cfg.Size
	end
	K.CreateMover(bar, "StanceBar", L["Stance Bar"], self:AuxBarDefaultPoint(), w, h)

	-- Forms change when a talent or spec does, and the buttons need telling what
	-- each form looks like whenever one is used.
	for _, event in ipairs({ "UPDATE_SHAPESHIFT_FORMS", "PLAYER_ENTERING_WORLD" }) do
		self:RegisterEvent(event, function()
			Module:UpdateStanceVisibility(bar)
		end)
	end
	-- SPELLS_CHANGED fires on zoning, mounting and every rank learned. The
	-- buttons, layout and state driver only need redoing when the form count
	-- moved, otherwise refreshing the icons is enough.
	local lastCount = GetNumShapeshiftForms() or 0
	self:RegisterEvent("SPELLS_CHANGED", function()
		local count = GetNumShapeshiftForms() or 0
		if count ~= lastCount then
			lastCount = count
			Module:UpdateStanceVisibility(bar)
		else
			Module:UpdateStanceState()
		end
	end)
	for _, event in ipairs({ "UPDATE_SHAPESHIFT_FORM", "UPDATE_SHAPESHIFT_USABLE", "UPDATE_SHAPESHIFT_COOLDOWN" }) do
		self:RegisterEvent(event, function()
			Module:UpdateStanceState()
		end)
	end

	self:RegisterEvent("UPDATE_BINDINGS", function()
		UpdateHotKeys(bar)
	end)
	UpdateHotKeys(bar)

	self:UpdateStanceVisibility(bar)
	return bar
end

-- Show the bar only when the class actually has forms, and never over a pet
-- battle, vehicle, or override bar. Buttons and the visibility driver are
-- protected, so a change that arrives in combat waits for combat to end.
function Module:UpdateStanceVisibility(bar)
	bar = bar or (self.bars and self.bars.StanceBar)
	if not bar then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("StanceBar", function()
			Module:UpdateStanceVisibility()
		end)
		return
	end
	self:UpdateStanceButtons()
	self:LayoutStanceBar()
	self:UpdateStanceState()
	if (GetNumShapeshiftForms() or 0) > 0 then
		RegisterStateDriver(bar, "visibility", "[petbattle][vehicleui][overridebar] hide; show")
	else
		UnregisterStateDriver(bar, "visibility")
		bar:Hide()
	end
end
