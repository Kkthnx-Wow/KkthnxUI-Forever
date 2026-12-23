--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/BlizzardFixes.lua
	Purpose:
		Workarounds for bugs in the game's own interface code. Each fix names the
		Blizzard file and function it covers, why it breaks, and when it can go.
		Fixes touch as little as possible and make no protected calls.
-----------------------------------------------------------------------------]]

local C_Timer = C_Timer
local C_AddOns = C_AddOns
local CreateFrame = CreateFrame
local InCombatLockdown = InCombatLockdown
local UnitClassBase = UnitClassBase

--[[
	Gamepad pet button flash (Blizzard_GamepadActionBars/Camelot/PetActionFlyout.lua)

	For hunters and warlocks the game mixes PetActionFlyoutButtonMixin into
	GamepadMainActionBarFrame.PageUnit.LeftClassAction at login. Its SetFlashing
	also flashes self.popup.AttackButton, but self.popup is only set when
	UpdateFlyoutPopup runs. OnShow, OnHide, PET_BAR_UPDATE and UNIT_FLAGS all
	reach SetFlashing before that, so the pet attacking throws
	"attempt to index field 'popup' (a nil value)", and a ticker started by the
	first ToggleFlash repeats the error every flash.

	The replacement only flashes the popup's attack button when a popup is
	attached. It is set on that one button, not on the shared mixin. Only
	UpdateFlash reads SetFlashing and only SetFlashing reads flashTicker, so no
	other Blizzard path reads a value we wrote. Nothing in it is protected.

	The trade-off is taint. OnShow, OnHide and OnEvent run our function through
	UpdateFlash, and OnShow and OnHide fire inside the Show or Hide call that
	caused them, so a protected call later in that execution can be blocked. A
	hook cannot stop the error. Whether the taint does harm is not measured yet
	(/kkdebug taint on the gamepad bar, pet attack in combat).

	Seen on build 1.60.1.70959. Remove once PetActionFlyout.lua guards self.popup.
]]
local function PetFlyoutSetFlashing(self, enabled)
	local function ToggleFlash(shouldShow)
		if shouldShow == nil then
			shouldShow = not self.Flash:IsShown()
		end

		local popup = self.popup
		local attackButton = popup and popup.AttackButton
		if attackButton and attackButton.Flash then
			attackButton.Flash:SetShown(shouldShow)
		end
		self.Flash:SetShown(shouldShow)
	end

	if enabled then
		if not self.flashTicker then
			self.flashTicker = C_Timer.NewTicker(ATTACK_BUTTON_FLASH_TIME or 0.4, function()
				ToggleFlash()
			end)
			ToggleFlash(true)
		end
	elseif self.flashTicker then
		self.flashTicker:Cancel()
		self.flashTicker = nil
		ToggleFlash(false)
	end
end

local petFlashFixed = false

local function FixGamepadPetFlash()
	if petFlashFixed then
		return
	end

	if not (C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("Blizzard_GamepadActionBars")) then
		return
	end

	local className = UnitClassBase and UnitClassBase("player")
	if className ~= "HUNTER" and className ~= "WARLOCK" then
		return
	end

	local bar = _G.GamepadMainActionBarFrame
	local page = bar and bar.PageUnit
	local button = page and page.LeftClassAction
	if not (button and button.SetFlashing and button.UpdateFlash and button.IsPetAttacking and button.Flash) then
		return
	end

	petFlashFixed = true

	-- A ticker started before the patch would keep calling the old closure.
	local oldTicker = button.flashTicker
	if oldTicker then
		oldTicker:Cancel()
		button.flashTicker = nil
	end

	button.SetFlashing = PetFlyoutSetFlashing
	button:UpdateFlash()
end

--[[
	Quest log count (Blizzard_UIPanels_Game/Mainline/QuestMapFrame.xml)

	"Quests: 29/40" hangs from the top right corner of its box, five units down,
	so it sits low and runs out of the box on the left. Here it goes to the middle
	of the box art, which starts five units left of the frame. The game only sets
	the text afterwards (QuestLogQuests_ShowQuestCount), so once is enough.

	Seen on build 1.60.1.71619. Remove once the text is centered in the XML.
]]
local COUNT_SHIFT = -2.5

local function FixQuestLogCount()
	local box, text = _G.QuestLogCount, _G.QuestLogQuestCount
	if box and text then
		text:ClearAllPoints()
		text:SetPoint("CENTER", box, "CENTER", COUNT_SHIFT, 0)
	end
end

-- The game applies the mixin from its own PLAYER_LOGIN callback, registered
-- before ours. After a reload in combat the pet's events come before the next
-- frame, so patch now. The second look covers our handler firing first.
local loader = CreateFrame("Frame")
loader:RegisterEvent("PLAYER_LOGIN")
loader:SetScript("OnEvent", function(self, event)
	if event == "PLAYER_REGEN_ENABLED" then
		self:UnregisterEvent(event)
		self:SetScript("OnEvent", nil)
		FixQuestLogCount()
		return
	end
	self:UnregisterEvent("PLAYER_LOGIN")
	-- The map can be protected in a fight, so after a reload in combat its text
	-- waits.
	if InCombatLockdown() then
		self:RegisterEvent("PLAYER_REGEN_ENABLED")
	else
		self:SetScript("OnEvent", nil)
		FixQuestLogCount()
	end
	FixGamepadPetFlash()
	C_Timer.After(0, FixGamepadPetFlash)
end)
