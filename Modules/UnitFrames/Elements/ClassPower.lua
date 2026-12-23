--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/ClassPower.lua
	Purpose:
		Combo points above the player frame, the one segmented class resource Forever
		has. Built only for the classes that use it, so the others keep no empty row
		above their health bar.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame

-- Holy power, soul shards and arcane charges are later resources oUF never
-- enables on this client.
local CLASS_POWER = {
	DRUID = true,
	ROGUE = true,
}

local MAX_SEGMENTS = 10

-- Shared with the nameplate row.
local COMBO_COLORS = K.ComboColors

-- Called when the maximum changes and when the holder resizes, since the real
-- width only exists after the spawn pass.
local function LayoutSegments(holder, count)
	local bars = holder.bars
	local width = holder:GetWidth()
	if not width or width <= 1 or count < 1 then
		return
	end

	local spacing = C.Unitframe.ClassPower.Spacing
	local barWidth = (width - spacing * (count - 1)) / count

	for i = 1, #bars do
		local bar = bars[i]
		bar:ClearAllPoints()
		bar:SetWidth(barWidth)
		if i == 1 then
			bar:SetPoint("TOPLEFT", holder, "TOPLEFT", 0, 0)
			bar:SetPoint("BOTTOMLEFT", holder, "BOTTOMLEFT", 0, 0)
		else
			bar:SetPoint("TOPLEFT", bars[i - 1], "TOPRIGHT", spacing, 0)
			bar:SetPoint("BOTTOMLEFT", bars[i - 1], "BOTTOMRIGHT", spacing, 0)
		end
	end

	holder.count = count
end

local function OnHolderResize(holder)
	LayoutSegments(holder, holder.count or 1)
end

-- Forever keeps combo points on a unit. They can move to another unit without
-- their count changing, and then no power event fires for oUF to act on.
local function OnComboTargetChanged(self)
	local element = self.ClassPower
	if element and element.ForceUpdate then
		element:ForceUpdate()
	end
end

-- Returns the holder and the array of bars oUF wants.
local function CreateSegmented(self, total)
	local db = C.Unitframe.ClassPower
	local holder = CreateFrame("Frame", nil, self)
	Module.StackUp(self, holder, db.Height)

	local bars = {}
	for i = 1, total do
		local bar = CreateFrame("StatusBar", nil, holder)
		bar:SetStatusBarTexture(Module.Texture())
		K.CreateBackground(bar, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
		K.CreateBorder(bar)
		bar:Hide()
		bars[i] = bar
	end

	holder.bars = bars
	holder.count = total
	holder:SetScript("OnSizeChanged", OnHolderResize)

	return holder, bars
end

function Module.ConfigureClassPower(self)
	local bars = self.ClassPower
	if bars then
		local holder = bars[1]:GetParent()
		holder:SetHeight(C.Unitframe.ClassPower.Height)
		OnHolderResize(holder)
	end
end

function Build.ClassPower(self)
	if not CLASS_POWER[K.Class] then
		return
	end

	local holder, bars = CreateSegmented(self, MAX_SEGMENTS)

	-- The only reliable moment to divide the row again. Arguments are (element,
	-- cur, max, hasCurChanged, hasMaxChanged, ...).
	bars.PostUpdate = function(_, _, max, _, hasMaxChanged)
		if hasMaxChanged and max and max > 0 then
			LayoutSegments(holder, max)
		end
	end
	-- Runs after oUF paints the row its single color, the only time it does.
	bars.PostUpdateColor = function()
		for i = 1, #bars do
			local col = COMBO_COLORS[i] or COMBO_COLORS[#COMBO_COLORS]
			bars[i]:SetStatusBarColor(col[1], col[2], col[3])
		end
	end

	self.ClassPower = bars
	self:RegisterEvent("COMBO_TARGET_CHANGED", OnComboTargetChanged, true)
	return bars
end
