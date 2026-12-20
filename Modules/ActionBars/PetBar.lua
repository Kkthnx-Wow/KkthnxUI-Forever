--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/PetBar.lua
	Purpose:
		The pet action bar. Reuses Blizzard's pet buttons: reparent them onto our
		own bar, skin them, and lay them out in a row. Blizzard keeps driving the
		pet action state. Shown only while a pet with an action bar exists.

		The one thing the stock bar no longer does is check range, since that ran
		from its OnUpdate and the bar itself is hidden. So it is done here, in the
		colours the numbered bars use.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("ActionBars")

local _G = _G
local InCombatLockdown = InCombatLockdown
local GetBindingKey = GetBindingKey
local GetBindingText = GetBindingText
local GetPetActionInfo = GetPetActionInfo
local GetPetActionSlotUsable = GetPetActionSlotUsable
local IsSecret = K.IsSecret
local max = math.max

local NUM_PET_SLOTS = NUM_PET_ACTION_SLOTS or 10
-- Seconds between two range checks, the stock bar's own pace.
local RANGE_INTERVAL = TOOLTIP_UPDATE_TIME or 0.2
local RANGE_INDICATOR = RANGE_INDICATOR or "●"
-- What the game gives a key that is in range.
local KEY_COLOR = ACTIONBAR_HOTKEY_FONT_COLOR or CreateColor(1, 1, 1)
local DEFAULT_RANGE_COLOR = { 0.8, 0.1, 0.1 }

-- button -> true while its ability is out of range. Kept out of the game's frames.
local outOfRange = setmetatable({}, { __mode = "k" })
-- button -> true while we have its icon, or its key, coloured.
local iconTinted = setmetatable({}, { __mode = "k" })
local keyTinted = setmetatable({}, { __mode = "k" })

-- Blizzard hides an empty pet button unless the grid is showing, and its own bar
-- draws slot art behind it. Ours has none, so an empty slot left a hole in the
-- row. A plain frame under each button, anchored to it, draws the same empty slot
-- the other bars show. It is not protected, so the button's own show and hide in
-- combat is left alone.
local function CreateEmptySlot(bar, button)
	local backing = CreateFrame("Frame", nil, bar)
	backing:SetAllPoints(button)
	backing:SetFrameLevel(max(button:GetFrameLevel() - 1, 0))

	local slot = backing:CreateTexture(nil, "BACKGROUND", nil, -8)
	slot:SetPoint("TOPLEFT", backing, "TOPLEFT", -2, 2)
	slot:SetPoint("BOTTOMRIGHT", backing, "BOTTOMRIGHT", 2, -2)
	slot:SetAtlas("UI-HUD-ActionBar-IconFrame-Slot")

	Module.SlotArt[backing] = slot
	K.CreateBorder(backing)
	return backing
end

-- Colour one button for its range, or put back what the game would show.
local function PaintRange(button)
	local db = C.ActionBar
	local mode = db.RangeColoring or "button"
	local out = outOfRange[button]
	local color = db.RangeColor or DEFAULT_RANGE_COLOR

	local icon = button.icon
	if out and mode == "button" then
		icon:SetVertexColor(color[1], color[2], color[3])
		iconTinted[button] = true
	elseif iconTinted[button] then
		iconTinted[button] = nil
		local usable = GetPetActionSlotUsable(button:GetID())
		local shade = (IsSecret(usable) or usable) and 1 or 0.4
		icon:SetVertexColor(shade, shade, shade)
	end

	local hotkey = button.HotKey
	local key = GetBindingKey("BONUSACTIONBUTTON" .. button:GetID())
	local showKey = db.PetBar.HotKey
	if out and mode == "hotkey" then
		-- No key to see, so the range dot stands in, as on the numbered bars.
		if not key or not showKey then
			hotkey:SetText(RANGE_INDICATOR)
			hotkey:SetAlpha(1)
			hotkey:Show()
		end
		hotkey:SetVertexColor(color[1], color[2], color[3])
		keyTinted[button] = true
	elseif keyTinted[button] then
		keyTinted[button] = nil
		hotkey:SetVertexColor(KEY_COLOR:GetRGB())
		hotkey:SetAlpha(showKey and 1 or 0)
		if key then
			hotkey:SetText(GetBindingText(key, true))
		else
			hotkey:Hide()
		end
	end
end

-- Ask the range of every pet ability. An out of range button is painted each time,
-- because the game writes the icon and the key on its own events. A secret answer
-- cannot be tested, so it counts as in range.
function Module:UpdatePetRange()
	local bar = self.bars.PetBar
	if not bar then
		return
	end
	for _, button in ipairs(bar.buttons) do
		local _, _, _, _, _, _, _, checksRange, inRange = GetPetActionInfo(button:GetID())
		local out = not IsSecret(checksRange) and not IsSecret(inRange) and checksRange and not inRange or nil
		if out or outOfRange[button] then
			outOfRange[button] = out
			PaintRange(button)
		end
	end
end

-- A child of the bar, so it only runs while the bar is on screen.
local function CreateRangeWatcher(bar)
	local watcher = CreateFrame("Frame", nil, bar)
	local elapsed = 0
	watcher:SetScript("OnShow", function()
		elapsed = RANGE_INTERVAL
	end)
	watcher:SetScript("OnUpdate", function(_, delta)
		elapsed = elapsed + delta
		if elapsed >= RANGE_INTERVAL then
			elapsed = 0
			Module:UpdatePetRange()
		end
	end)
	return watcher
end

-- The game repaints the icon on every pet event. Tint it again in the same frame
-- so it does not flicker until the next check.
local function OnButtonState(button)
	if outOfRange[button] then
		PaintRange(button)
	end
end

function Module:CreatePetBar()
	local cfg = C.ActionBar.PetBar
	if not cfg or not cfg.Enable then
		return
	end

	local bar = CreateFrame("Frame", "KKUI_PetBar", UIParent, "SecureHandlerStateTemplate")
	bar.key = "PetBar"
	bar.buttons = {}
	bar.backings = {}

	for i = 1, NUM_PET_SLOTS do
		local button = _G["PetActionButton" .. i]
		if button then
			button:SetParent(bar)
			self:StyleAuxButton(button)
			self:StylePetFlash(button)
			if button.UpdateButtonState then
				hooksecurefunc(button, "UpdateButtonState", OnButtonState)
			end
			if C.ActionBar.ShowGrid then
				bar.backings[i] = CreateEmptySlot(bar, button)
			end
			bar.buttons[i] = button
		end
	end

	self.bars.PetBar = bar
	bar.rangeWatcher = CreateRangeWatcher(bar)
	self:LayoutPetBar()

	K.CreateMover(bar, "PetBar", L["Pet Bar"], self:AuxBarDefaultPoint(), bar:GetWidth(), bar:GetHeight())

	-- Only visible with a controllable pet, and never in a pet battle or while an
	-- override, vehicle, possess, or shapeshift bar has taken over (some quests put
	-- a bonus bar on the pet state, which otherwise showed this bar spuriously).
	RegisterStateDriver(bar, "visibility", "[petbattle][overridebar][vehicleui][possessbar][shapeshift] hide; [pet] show; hide")
	self:ApplyAuxHotKeys(bar, cfg)
	self:SetupFade(bar, cfg)

	return bar
end

-- Lay the pet buttons out from the current settings. Out of combat only.
function Module:LayoutPetBar()
	local bar = self.bars.PetBar
	if not bar then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("PetBarLayout", function()
			Module:LayoutPetBar()
		end)
		return
	end
	self:LayoutAuxGrid(bar, C.ActionBar.PetBar)

	-- The range options can have changed, so every mark is settled again.
	for _, button in ipairs(bar.buttons) do
		PaintRange(button)
	end
	bar.rangeWatcher:SetShown(C.ActionBar.RangeColoring ~= "none")
end
