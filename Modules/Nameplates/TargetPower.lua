--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/TargetPower.lua
	Purpose:
		The player's combo points as a segmented bar over the target's nameplate.
		One bar moves to whichever plate is the target.

		Like the game's own combo points on the target frame, the row only shows
		while the target holds at least one point.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local CreateFrame = CreateFrame
local floor = math.floor
local GetComboPoints = GetComboPoints
local UnitPowerMax = UnitPowerMax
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

-- The token UNIT_POWER_UPDATE carries for combo points. Every other power the
-- player has (energy, mana, rage) raises the same event, often several times a
-- second, and none of it concerns this row.
local eventToken = "COMBO_POINTS"

local holder

-- The target plate the row is anchored to, nil when the target has none or
-- cannot hold combo points.
local currentPlate

-- Wide enough that the shadows, which reach 3 units outside each segment, do not
-- overlap.
local SPACING = 6

-- Fills the full health bar width with whole-pixel segments. The pixels left
-- over after flooring go one each to the first few segments.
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

-- Points are counted per target, so a druid who leaves cat form keeps the
-- points on that target, and the game's target frame keeps showing them. The
-- row does the same and needs no form check.
local function Update()
	if not holder or not powerType then
		return
	end
	if not currentPlate then
		holder:Hide()
		return
	end
	-- Forever stores combo points on the target. UnitPower is the player's whole
	-- pool, which would show points on a mob that holds none.
	local cur = GetComboPoints("player", "target")
	local max = UnitPowerMax("player", powerType)
	if IsSecret(cur) or IsSecret(max) or not cur or cur < 1 or not max or max < 1 then
		holder:Hide()
		return
	end
	if max > MAX_SEGMENTS then
		max = MAX_SEGMENTS
	end

	Layout(max)
	for i = 1, max do
		local bar = holder.bars[i]
		if i <= cur then
			local col = COMBO_COLORS[i] or COMBO_COLORS[#COMBO_COLORS]
			bar.Fill:SetVertexColor(col[1], col[2], col[3], 1)
		else
			bar.Fill:SetVertexColor(EMPTY[1], EMPTY[2], EMPTY[3], 0.8)
		end
	end
	holder:Show()
end

-- force is set for a target change. Plates come and go all the time in a crowd,
-- and those only matter when they move the target onto a different plate.
-- leaving is a plate on its way back to the pool, which the game can still hand
-- out for the target during its own removed event.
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
	local plate = attackable and C_NamePlate and C_NamePlate.GetNamePlateForUnit and C_NamePlate.GetNamePlateForUnit("target")
	if leaving and plate == leaving then
		plate = nil
	end
	if not force and plate == currentPlate then
		return
	end
	currentPlate = plate
	if plate then
		-- A child of the plate, so it takes the nameplate scale and stays as wide as
		-- the scaled health bar.
		holder:SetParent(plate)
		holder:ClearAllPoints()
		-- Above the name line.
		holder:SetPoint("BOTTOM", plate, "TOP", 0, 14)
		-- Shown by Update only while the target holds a point.
		Update()
	else
		holder:SetParent(UIParent)
		holder:Hide()
	end
end

-- The bar width may have changed, so the segments are laid out again.
function Module:RefreshTargetPower()
	if not holder then
		return
	end
	holder.count = nil
	holder:SetWidth(C.Nameplate.Width)
	Update()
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
		-- The soft shadow of the plates, not the hard border.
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
	watcher:RegisterEvent("PLAYER_TARGET_CHANGED")
	-- A duel or a guard turning on you makes the same target attackable.
	watcher:RegisterUnitEvent("UNIT_FACTION", "target", "player")
	watcher:RegisterUnitEvent("UNIT_FLAGS", "target")
	-- Points can move to another unit without their count changing, and then no
	-- power event fires.
	watcher:RegisterEvent("COMBO_TARGET_CHANGED")
	watcher:RegisterEvent("NAME_PLATE_UNIT_ADDED")
	watcher:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
	watcher:SetScript("OnEvent", function(_, event, unit, powerToken)
		if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
			-- Both events carry the power token. One for another power is skipped.
			-- The row is hidden at zero points, so the first point has to reach it.
			if currentPlate and (not powerToken or powerToken == eventToken) then
				Update()
			end
		elseif event == "COMBO_TARGET_CHANGED" then
			if currentPlate then
				Update()
			end
		elseif event == "NAME_PLATE_UNIT_REMOVED" then
			Reanchor(false, unit and C_NamePlate.GetNamePlateForUnit(unit))
		else
			Reanchor(event == "PLAYER_TARGET_CHANGED")
		end
	end)

	Reanchor(true)
end
