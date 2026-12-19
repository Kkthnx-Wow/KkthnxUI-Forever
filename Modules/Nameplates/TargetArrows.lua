--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/TargetArrows.lua
	Purpose:
		A pair of arrows pointing in at the health bar of the plate you target.
		Each has a thin soft shadow, drawn round its own shape
		(Tools/target-arrows.py). The elite icon and the quest marker keep their
		places at the ends of the bar and the arrows move out past them.

		Plates shown as a name or a badge have no bar and keep their own glow.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")
local oUF = K.oUF

local CreateFrame = CreateFrame
local max = math.max
local next = next
local IsSecret = K.IsSecret

local SHEET = K.MediaFolder .. "Textures\\TargetArrows.tga"

-- Column of each style in the sheet, and how wide its shape is there. The shape
-- is 36 of the cell's 64 pixels high (the long dagger less), the rest is room for
-- the shadow.
local STYLES = {
	Chevrons = { column = 0, width = 34 },
	Barbed = { column = 1, width = 23 },
	Solid = { column = 2, width = 41 },
	Spearheads = { column = 3, width = 36 },
	Winged = { column = 4, width = 34 },
	Daggers = { column = 5, width = 46 },
	Framed = { column = 6, width = 33 },
}
local CELL, SHAPE = 64, 36
-- From the bar to the tip of the arrow. The plate's glow and the arrow's shadow
-- each reach 4 pixels out, and any closer the black darkened the gold.
local GAP = 7
-- From an icon at the end of the bar, which has no glow.
local ICON_GAP = 4
local GOLD = { 1, 0.9, 0.2 }

-- Shapes and shadows are drawn for three sizes, so the edges stay smooth and the
-- shadow equally thin. The shadows start three rows below.
local COLUMNS, ROWS, SHADOWS = 8, 8, 3
local function SizeRow(size)
	return size < 18 and 0 or size < 24 and 1 or 2
end

local function BuildArrows(self)
	-- A child of the bar, so it hides with it, and below the bar's level, so the
	-- crowd control icon is drawn over it when both want the same spot.
	local holder = CreateFrame("Frame", nil, self.Health)
	holder:SetFrameLevel(max(0, self.Health:GetFrameLevel() - 1))
	holder:SetAllPoints()
	holder:Hide()
	for _, side in next, { "Left", "Right" } do
		local shadow = holder:CreateTexture(nil, "ARTWORK", nil, 1)
		shadow:SetTexture(SHEET)
		shadow:SetVertexColor(0, 0, 0)
		local shape = holder:CreateTexture(nil, "ARTWORK", nil, 2)
		shape:SetTexture(SHEET)
		shadow:SetAllPoints(shape)
		-- Snapped, each arrow rounds to a whole pixel on its own, and one side
		-- sat a pixel further from the bar than the other.
		K.DisablePixelSnap(shape)
		K.DisablePixelSnap(shadow)
		holder[side], holder[side .. "Shadow"] = shape, shadow
	end
	self.TargetArrows = holder
	return holder
end

local function ArrowColor(self, choice)
	if choice == "White" then
		return 1, 1, 1
	elseif choice == "Class" then
		return K.ClassColorRGB(K.Class)
	elseif choice == "Reaction" then
		-- Hostile when the game hides it, like the health bar. The preview's target
		-- is an enemy with no unit behind it.
		local reactions = oUF.colors.reaction
		local index = not self.__previewTarget and K.UnitReactionIndex(self.unit) or 2
		local color = reactions[index] or reactions[2]
		if color then
			return color:GetRGB()
		end
	end
	return GOLD[1], GOLD[2], GOLD[3]
end

-- Apart from the shape, since the reaction can change with the target still up.
local function Paint(self, holder, choice)
	local r, g, b = ArrowColor(self, choice)
	if holder.r == r and holder.g == g and holder.b == b then
		return
	end
	holder.r, holder.g, holder.b = r, g, b
	holder.Left:SetVertexColor(r, g, b)
	holder.Right:SetVertexColor(r, g, b)
end

-- Shape and size, written again only after an option changed.
local function Dress(holder, db, style)
	if holder.style == style and holder.size == db.TargetArrowSize then
		return
	end
	holder.style, holder.size = style, db.TargetArrowSize
	holder.left, holder.right = nil, nil

	local cell = db.TargetArrowSize * CELL / SHAPE
	local row = SizeRow(db.TargetArrowSize)
	local x1 = style.column / COLUMNS
	local x2 = x1 + 1 / COLUMNS
	for _, side in next, { "Left", "Right" } do
		local from, to = x1, x2
		if side == "Right" then
			from, to = x2, x1
		end
		holder[side]:SetSize(cell, cell)
		holder[side]:SetTexCoord(from, to, row / ROWS, (row + 1) / ROWS)
		holder[side .. "Shadow"]:SetTexCoord(from, to, (SHADOWS + row) / ROWS, (SHADOWS + row + 1) / ROWS)
	end
	-- Clear space between the cell's edge and the shape.
	holder.pad = (CELL - style.width) / 2 / CELL * cell
end

-- How far from the bar each arrow stops, past the icon at that end if one is up.
local function LeftReach(self)
	local icon = self.Classification
	return icon and icon:IsShown() and icon:GetWidth() + 1 + ICON_GAP or GAP
end

local function RightReach(self)
	local quest = self.QuestIcon
	if not (quest and quest:IsShown()) then
		return GAP
	end
	local reach = ICON_GAP + quest:GetWidth() + (quest.__typeArt and 4 or 1)
	local count = self.QuestCount
	local width = count and count:GetStringWidth()
	if not IsSecret(width) and width and width > 0 then
		reach = reach + width + (quest.__texture and 1 or -4)
	end
	return reach
end

-- Runs after the health pass has settled the icons and whether this is the
-- target (Style.lua), so on every other plate it is one check.
function Module.UpdateTargetArrows(self)
	local db = C.Nameplate
	local style = self.__isTarget and not self.__nameOnly and STYLES[db.TargetArrows]
	local holder = self.TargetArrows
	if not style then
		if holder then
			holder:Hide()
		end
		return
	end

	holder = holder or BuildArrows(self)
	Dress(holder, db, style)
	Paint(self, holder, db.TargetArrowColor)
	local left, right = LeftReach(self), RightReach(self)
	if holder.left ~= left then
		holder.left = left
		holder.Left:ClearAllPoints()
		holder.Left:SetPoint("RIGHT", self.Health, "LEFT", holder.pad - left, 0)
	end
	if holder.right ~= right then
		holder.right = right
		holder.Right:ClearAllPoints()
		holder.Right:SetPoint("LEFT", self.Health, "RIGHT", right - holder.pad, 0)
	end
	holder:Show()
end

-- An option changed.
function Module:RefreshTargetArrows()
	for _, frame in next, oUF.objects do
		if frame.Health and frame.unit and (frame.isNamePlate or frame.__previewTarget) then
			Module.UpdateTargetHighlight(frame)
			Module.UpdateTargetArrows(frame)
		end
	end
end
