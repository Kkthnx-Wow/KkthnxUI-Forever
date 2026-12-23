-- Target arrows beside the nameplate health bar: only on the target, clear of
-- the elite icon and quest marker, and following their options without a reload.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.oUF = { objects = {} }
sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/TargetArrows.lua")
local NP = sandbox:module("Nameplates")
local db = C.Nameplate
check(db.TargetArrows == "Chevrons" and db.TargetArrowSize == 20, "chevrons are on by default")

local function Icon(width)
	local icon = { width = width, shown = false }
	function icon:IsShown()
		return self.shown
	end
	function icon:GetWidth()
		return self.width
	end
	return icon
end

local plate = sandbox.newFrame(sandbox, "Frame")
plate.Health = sandbox.newFrame(sandbox, "StatusBar")
plate.unit, plate.isNamePlate, plate.__nameOnly, plate.__isTarget = "nameplate1", true, false, false
plate.Classification, plate.QuestIcon = Icon(18), Icon(20)
local text = 0
plate.QuestCount = {
	GetStringWidth = function()
		return text
	end,
}
-- A fake frame answers any unknown field, a real one has none yet.
plate.TargetArrows = false

NP.UpdateTargetArrows(plate)
check(plate.TargetArrows == false, "a plate that is not the target builds nothing")

plate.__isTarget = true
NP.UpdateTargetArrows(plate)
local arrows = plate.TargetArrows
check(arrows and arrows:IsShown(), "the target gets its arrows")

local function X(side)
	local _, _, _, x = arrows[side]:GetPoint(1)
	return x
end
local left, right = X("Left"), X("Right")
check(left == -right, "both sides stand equally far from the bar")
check(math.abs(left - arrows.pad + 7) < 1e-6, "the tip stops 7 pixels short of the bar")

plate.Classification.shown = true
NP.UpdateTargetArrows(plate)
check(X("Left") == left + 7 - 19 - 4 and X("Right") == right, "an elite icon moves only the left arrow out")
plate.Classification.shown = false

plate.QuestIcon.shown, text = true, 22
NP.UpdateTargetArrows(plate)
check(X("Left") == left and X("Right") == right - 7 + 4 + 20 + 1 + 22 - 4, "a quest marker and its count move the right arrow out")
plate.QuestIcon.__texture, plate.QuestIcon.__typeArt = "Crosshair_Attack_48", true
NP.UpdateTargetArrows(plate)
check(X("Right") == right - 7 + 4 + 20 + 4 + 22 + 1, "the objective icons have their own gap")
plate.QuestIcon.shown = false
NP.UpdateTargetArrows(plate)
check(X("Right") == right, "and the arrow comes back when the marker goes")

plate.__nameOnly = true
NP.UpdateTargetArrows(plate)
check(not arrows:IsShown(), "a name-only plate shows none")
plate.__nameOnly = false

-- The options go through the refresh, with the highlight pass deciding the target.
K.oUF.objects[1] = plate
NP.UpdateTargetHighlight = function(self)
	self.__isTarget = true
end
db.TargetArrowSize = 28
NP:RefreshTargetArrows()
check(arrows:IsShown() and math.abs(arrows.Left:GetWidth() - 28 * 64 / 36) < 1e-6, "a new size shows at once")
check(X("Left") == -X("Right"), "and the arrows are placed again for it")
for _, style in ipairs({ "Barbed", "Solid", "Spearheads", "Winged", "Daggers", "Framed" }) do
	db.TargetArrows = style
	NP:RefreshTargetArrows()
	check(arrows:IsShown(), style .. " is a style")
end
db.TargetArrows = "Off"
NP:RefreshTargetArrows()
check(not arrows:IsShown(), "Off hides them")

plate.__isTarget = false
db.TargetArrows = "Chevrons"
NP.UpdateTargetArrows(plate)
check(not arrows:IsShown(), "a plate that stops being the target loses them")

-- The sheet's cells, read straight from the file: 18 byte header, then rows of
-- BGRA from the bottom up.
local sheet = getfenv(0).io.open("Media/Textures/TargetArrows.tga", "rb")
check(sheet ~= nil, "the sheet is there")
if sheet then
	local data = sheet:read("*a")
	sheet:close()
	local function Alpha(x, y)
		return data:byte(18 + ((511 - y) * 512 + x) * 4 + 4)
	end
	check(#data >= 18 + 512 * 512 * 4 and data:byte(13) + data:byte(14) * 256 == 512 and data:byte(15) + data:byte(16) * 256 == 512 and data:byte(18) < 32, "it is 512 x 512, stored from the bottom up")
	local clean = true
	for column = 0, 6 do
		for row = 0, 5 do
			for i = 0, 63 do
				local x, y = column * 64, row * 64
				clean = clean and Alpha(x + i, y) == 0 and Alpha(x + i, y + 63) == 0 and Alpha(x, y + i) == 0 and Alpha(x + 63, y + i) == 0
			end
		end
	end
	check(clean, "no shadow is cut off at the edge of its cell")
	check(Alpha(160, 32) == 255 and Alpha(160, 3 * 64 + 32) > 100, "shapes come first, then their shadows")
end
