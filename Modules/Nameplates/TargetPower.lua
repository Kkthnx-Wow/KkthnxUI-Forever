--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/TargetPower.lua
	Purpose:
		Show the player's class resource (combo points, chi, holy power, and the
		like) as a segmented bar that follows the current target's nameplate. One
		bar re-anchors to whichever plate is the target rather than a widget on
		every plate.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local CreateFrame = CreateFrame
local floor = math.floor
local GetComboPoints = GetComboPoints
local UnitPower = UnitPower
local UnitPowerMax = UnitPowerMax
local UnitPowerType = UnitPowerType
local UnitExists = UnitExists
local UnitCanAttack = UnitCanAttack
local IsSecret = K.IsSecret
local C_NamePlate = C_NamePlate
local Enum = Enum

-- Class resource each class shows here. Forever only has combo points.
local POWER_BY_CLASS = {
	ROGUE = Enum.PowerType.ComboPoints,
	DRUID = Enum.PowerType.ComboPoints,
}

-- Combo-point ramp, the same table the unit-frame class power row uses.
local COMBO_COLORS = K.ComboColors
local EMPTY = { 0.15, 0.15, 0.15 }

local MAX_SEGMENTS = 10
local powerType = POWER_BY_CLASS[K.Class]
local isCombo = K.Class == "ROGUE" or K.Class == "DRUID"

-- Fill colour for a non-combo resource, taken from the same power token the
-- unit frame uses so the nameplate and the player frame match. Falls back to the
-- theme accent. Empty on Forever, where combo points are the only resource.
local POWER_TOKEN = {}
-- The token UNIT_POWER_UPDATE carries for each resource. Every other power the
-- player has (mana, energy, rage) raises the same event, often several times a
-- second, and none of it concerns this row.
local EVENT_TOKEN = {
	[Enum.PowerType.ComboPoints] = "COMBO_POINTS",
}
local eventToken = powerType and EVENT_TOKEN[powerType]

local FILLED = { K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3] }
local token = powerType and POWER_TOKEN[powerType]
local tokenColor = token and _G.PowerBarColor and _G.PowerBarColor[token]
if tokenColor then
	FILLED = { tokenColor.r, tokenColor.g, tokenColor.b }
end

local holder

-- Druids only build combo points in cat form, which is the only form that runs
-- on energy. Bear, caster and travel forms get no row.
local isDruid = K.Class == "DRUID"
local ENERGY = Enum.PowerType.Energy

local function PowerActive()
	if not isDruid then
		return true
	end
	local current = UnitPowerType("player")
	return not IsSecret(current) and current == ENERGY
end

-- Match the spacing we use elsewhere so our borders clear each other instead of
-- overlapping (our border extends a few pixels outside each segment).
local SPACING = 6

-- Fill the full health-bar width end to end with whole-pixel segments. Flooring
-- alone left a gap, so the leftover pixels are handed out one each to the first
-- few segments. The holder is the exact health width and centre-anchored to the
-- plate, so the row lines up with the health bar below.
local function Layout(count)
	if count < 1 or holder.count == count then
		return
	end
	holder.count = count
	local target = C.Nameplate.Width
	holder:SetWidth(target)

	local avail = target - SPACING * (count - 1)
	local barWidth = floor(avail / count)
	if barWidth < 1 then
		barWidth = 1
	end
	local remainder = avail - barWidth * count

	local x = 0
	for i = 1, MAX_SEGMENTS do
		local bar = holder.bars[i]
		if i <= count then
			local w = barWidth + (i <= remainder and 1 or 0)
			bar:ClearAllPoints()
			bar:SetWidth(w)
			bar:SetPoint("TOPLEFT", holder, "TOPLEFT", x, 0)
			bar:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", x, 0)
			bar:Show()
			x = x + w + SPACING
		else
			bar:Hide()
		end
	end
end

local function Update()
	if not holder or not powerType then
		return
	end
	-- Forever stores combo points on the target. UnitPower is the player's whole
	-- pool, which would show points on a mob that holds none.
	local cur
	if powerType == Enum.PowerType.ComboPoints then
		cur = GetComboPoints("player", "target")
	else
		cur = UnitPower("player", powerType)
	end
	local max = UnitPowerMax("player", powerType)
	if IsSecret(cur) or IsSecret(max) or not max or max < 1 then
		holder:Hide()
		return
	end

	Layout(max)
	for i = 1, max do
		local bar = holder.bars[i]
		if i <= cur then
			local col = isCombo and (COMBO_COLORS[i] or COMBO_COLORS[#COMBO_COLORS]) or FILLED
			bar.Fill:SetVertexColor(col[1], col[2], col[3], 1)
		else
			bar.Fill:SetVertexColor(EMPTY[1], EMPTY[2], EMPTY[3], 0.8)
		end
	end
end

-- force is set for a target change. Plates come and go all the time in a crowd,
-- and those only matter when they move the target onto a different plate.
local currentPlate

-- leaving is a plate on its way back to the pool. The game can still hand it out
-- for the target during its own removed event, and the row must not stay on it.
local function Reanchor(force, leaving)
	if not holder then
		return
	end
	-- Combo points only land on something you can attack, so a friendly or
	-- neutral target (a vendor, a quest giver) gets no empty row over its name.
	local attackable = UnitExists("target") and UnitCanAttack("player", "target")
	if IsSecret(attackable) then
		attackable = false
	end
	local plate = attackable and PowerActive() and C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit("target")
	if leaving and plate == leaving then
		plate = nil
	end
	if not force and plate == currentPlate then
		return
	end
	currentPlate = plate
	if plate then
		-- Parent to the plate so the bar inherits the nameplate scale, otherwise a
		-- UIParent-scaled bar is wider/narrower than the scaled health bar.
		holder:SetParent(plate)
		holder:ClearAllPoints()
		-- Sit above the name line rather than on top of it.
		holder:SetPoint("BOTTOM", plate, "TOP", 0, 14)
		holder:Show()
		Update()
	else
		holder:SetParent(UIParent)
		holder:Hide()
	end
end

function Module:SetupTargetPower()
	if not powerType or not C.Nameplate.TargetPower then
		return
	end

	holder = CreateFrame("Frame", "KKUI_NamePlateTargetPower", UIParent)
	holder:SetSize(C.Nameplate.Width, 11)
	holder:Hide()

	holder.bars = {}
	for i = 1, MAX_SEGMENTS do
		local bar = CreateFrame("Frame", nil, holder)
		K.CreateBackground(bar, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
		-- Match the nameplate look. A soft shadow rather than the hard border.
		K.CreateShadow(bar, 3)
		local fill = bar:CreateTexture(nil, "ARTWORK")
		K.SetTextureAsset(fill, K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
		fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 1, -1)
		fill:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -1, 1)
		bar.Fill = fill
		bar:Hide()
		holder.bars[i] = bar
	end

	local watcher = CreateFrame("Frame")
	watcher:RegisterUnitEvent("UNIT_POWER_UPDATE", "player")
	watcher:RegisterUnitEvent("UNIT_MAXPOWER", "player")
	if isDruid then
		-- A shapeshift swaps the power type, which shows or hides the row.
		watcher:RegisterUnitEvent("UNIT_DISPLAYPOWER", "player")
	end
	watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
	-- Points can move to another unit without their count changing, and then no
	-- power event fires.
	watcher:RegisterEvent("COMBO_TARGET_CHANGED")
	watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	watcher:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	watcher:SetScript("OnEvent", function(_, event, unit, powerToken)
		if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
			-- Both events carry the power token. One for another power is skipped.
			if holder:IsShown() and (not powerToken or not eventToken or powerToken == eventToken) then
				Update()
			end
		elseif event == "COMBO_TARGET_CHANGED" then
			if holder:IsShown() then
				Update()
			end
		elseif event == "NAME_PLATE_UNIT_REMOVED" then
			Reanchor(false, unit and C_NamePlate.GetNamePlateForUnit(unit))
		else
			Reanchor(event == "PLAYER_TARGET_CHANGED" or event == "UNIT_DISPLAYPOWER")
		end
	end)

	Reanchor(true)
end
