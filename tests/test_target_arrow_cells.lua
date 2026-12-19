-- The target arrows read the right cells of their sheet at every size: a shape
-- softened for that size, and the shadow drawn for the same one.
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.DisablePixelSnap = function() end
K.oUF = { objects = {} }
sandbox:module("Nameplates")
if not pcall(K.GetModule, K, "Nameplates") or not K:GetModule("Nameplates") then
	K:NewModule("Nameplates")
end
sandbox:load("Modules/Nameplates/TargetArrows.lua")
local Module = K:GetModule("Nameplates")

local plate = sandbox.newFrame(sandbox, "Frame")
plate.Health = sandbox.newFrame(sandbox, "StatusBar", nil, plate)
plate.__isTarget, plate.__nameOnly = true, false
plate.TargetArrows, plate.Classification, plate.QuestIcon = false, false, false

C.Nameplate.TargetArrows = "Barbed"
C.Nameplate.TargetArrowSize = 20
Module.UpdateTargetArrows(plate)
local holder = plate.TargetArrows
local coords = {}
for _, key in ipairs({ "Left", "LeftShadow", "Right", "RightShadow" }) do
	holder[key].SetTexCoord = function(_, ...)
		coords[key] = { ... }
	end
end

-- Changing the style as well makes every size dress the arrows again.
for i, case in ipairs({ { 14, 0 }, { 17, 0 }, { 18, 1 }, { 23, 1 }, { 24, 2 }, { 28, 2 } }) do
	local size, row = case[1], case[2]
	C.Nameplate.TargetArrowSize = size
	C.Nameplate.TargetArrows = i % 2 == 0 and "Barbed" or "Solid"
	local column = i % 2 == 0 and 1 or 2
	Module.UpdateTargetArrows(plate)
	local left, shadow, right = coords.Left, coords.LeftShadow, coords.Right
	check(left[1] == column / 8 and left[2] == (column + 1) / 8, "size " .. size .. " reads its style's column")
	check(left[3] == row / 8 and left[4] == (row + 1) / 8, "size " .. size .. " reads shape row " .. row)
	check(shadow[3] == (row + 3) / 8 and shadow[4] == (row + 4) / 8, "size " .. size .. " reads the shadow drawn for it")
	check(right[1] == left[2] and right[2] == left[1] and right[3] == left[3], "the right arrow is the left one mirrored")
	check(holder.Left:GetWidth() == holder.Right:GetWidth(), "both arrows are the same size")
end
check(holder:IsShown(), "the arrows show on the target")

-- The tip has to stop the same 7 pixels from the bar in every style, so the
-- width each one is given has to match its shape in the sheet.
local sheet = getfenv(0).io.open("Media/Textures/TargetArrows.tga", "rb")
local data = sheet:read("*a")
sheet:close()
C.Nameplate.TargetArrowSize = 28
for column, style in ipairs({ "Chevrons", "Barbed", "Solid", "Spearheads", "Winged", "Daggers", "Framed" }) do
	C.Nameplate.TargetArrows = style
	Module.UpdateTargetArrows(plate)
	check(coords.Left[1] == (column - 1) / 8, style .. " reads its own column")
	local last = 0
	for x = 0, 63 do
		for y = 128, 191 do
			if data:byte(18 + ((511 - y) * 512 + (column - 1) * 64 + x) * 4 + 4) > 60 then
				last = x
			end
		end
	end
	local pad = (63 - last) / 64 * holder.Left:GetWidth()
	check(math.abs(pad - holder.pad) < 1.2, style .. " stops 7 pixels from the bar, off by " .. pad - holder.pad)
end
plate.__isTarget = false
Module.UpdateTargetArrows(plate)
check(not holder:IsShown(), "and go when it is not the target")
