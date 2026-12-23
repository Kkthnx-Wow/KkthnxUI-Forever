--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/PossessBar.lua
	Purpose:
		The possess bar, shown while you control another unit (mind control, some
		vehicles and cutscene mounts): Blizzard's possess buttons on our own
		movable bar. Blizzard still handles what a click does.

		Filling the buttons in was the stock controller's job, which is switched
		off with the other stock bars, and the buttons are created hidden. So they
		are shown once here, out of combat, and the icons are set from the possess
		events.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local _G = _G

local InCombatLockdown = InCombatLockdown
local GetPossessInfo = GetPossessInfo

local NUM_POSSESS_SLOTS = _G.NUM_POSSESS_SLOTS or 2

-- The game switches the cancel button off once it has asked a taxi to land
-- early, and only its own bar, which no longer updates, switches it back on.
-- Enable is refused on these buttons in combat.
local function EnableButtons()
	local bar = Module.bars and Module.bars.PossessBar
	if not bar then
		return
	end
	for _, button in ipairs(bar.buttons) do
		if not button:IsEnabled() then
			if InCombatLockdown() then
				K.DeferCombat("PossessButtonsEnable", EnableButtons)
				return
			end
			button:Enable()
		end
	end
end

-- The second slot is always the cancel button. Plain texture calls, so it can
-- run in combat, which is when mind control tends to begin.
function Module:UpdatePossessState()
	local bar = self.bars and self.bars.PossessBar
	if not bar then
		return
	end
	for index, button in ipairs(bar.buttons) do
		local texture = GetPossessInfo(index)
		button.icon:SetTexture(texture)
		button.icon:SetDesaturated(false)
		button.icon:SetVertexColor(1, 1, 1)
		if button.cooldown then
			button.cooldown:Hide()
		end
		button:SetChecked(false)
	end
	EnableButtons()
end

function Module:LayoutPossessBar()
	local bar = self.bars and self.bars.PossessBar
	if not bar then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("PossessBarLayout", function()
			Module:LayoutPossessBar()
		end)
		return
	end
	self:LayoutAuxGrid(bar, C.ActionBar.PossessBar)
end

function Module:CreatePossessBar()
	local cfg = C.ActionBar.PossessBar
	if not cfg or not cfg.Enable then
		return
	end

	local bar = CreateFrame("Frame", "KKUI_PossessBar", UIParent, "SecureHandlerStateTemplate")
	bar.key = "PossessBar"
	bar.buttons = {}

	for i = 1, NUM_POSSESS_SLOTS do
		local button = _G["PossessButton" .. i]
		if button then
			button:SetParent(bar)
			self:StyleAuxButton(button)
			bar.buttons[i] = button
		end
	end

	if #bar.buttons == 0 then
		return
	end

	self.bars.PossessBar = bar
	self:LayoutPossessBar()

	-- The visibility driver decides whether the bar is on screen, so both buttons
	-- can stay shown. Showing them is refused in combat.
	local function ShowButtons()
		if InCombatLockdown() then
			K.DeferCombat("PossessButtons", ShowButtons)
			return
		end
		for _, button in ipairs(bar.buttons) do
			button:SetAttribute("statehidden", nil)
			button:Show()
		end
	end
	ShowButtons()

	K.CreateMover(bar, "PossessBar", L["Possess Bar"], { "BOTTOM", UIParent, "BOTTOM", 0, 174 }, bar:GetWidth(), bar:GetHeight())

	-- Hidden in a vehicle UI like Blizzard's own bar, which shows only when the
	-- possess bar is visible and the player has no vehicle UI
	-- (PossessActionBarMixin:Update).
	-- overridebar is left out on purpose. It is not established that mind control
	-- never sets it, and hiding the bar there would hide the cancel button.
	RegisterStateDriver(bar, "visibility", "[petbattle][vehicleui] hide; [possessbar] show; hide")
	self:ApplyAuxHotKeys(bar, cfg)
	self:SetupFade(bar, cfg)

	for _, event in ipairs({ "UPDATE_POSSESS_BAR", "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR", "PLAYER_ENTERING_WORLD" }) do
		self:RegisterEvent(event, function()
			Module:UpdatePossessState()
		end)
	end
	self:UpdatePossessState()

	-- Records the states that decide visibility each time the bar shows. Off until
	-- /kkdebug possess.
	local stream = K.Debug and K.Debug.Register("possess", "Possess bar visibility and the states behind it")
	if stream then
		bar:HookScript("OnShow", function(self)
			-- stylua: ignore
			stream:Log(
				"possess bar shown: IsPossessBarVisible=%s UnitHasVehicleUI=%s HasOverrideActionBar=%s HasVehicleActionBar=%s slot1=%s slot2=%s",
				tostring(C_ActionBar.IsPossessBarVisible()),
				tostring(UnitHasVehicleUI("player")),
				tostring(C_ActionBar.HasOverrideActionBar()),
				tostring(C_ActionBar.HasVehicleActionBar()),
				tostring((GetPossessInfo(1))),
				tostring((GetPossessInfo(2)))
			)
		end)
		bar:HookScript("OnHide", function()
			stream:Log("possess bar hidden")
		end)
	end

	return bar
end
