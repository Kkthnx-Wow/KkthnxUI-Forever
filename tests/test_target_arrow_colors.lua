-- The color of the target arrows: gold, white, the player's class or how the
-- target feels about the player, changing live, and the old class color switch
-- carried over.
local env = sandbox.env
local K, C = sandbox:loadCore()
env.KkthnxUIDB = { profiles = {
	On = { Nameplate = { TargetArrowClassColor = true } },
	Off = { Nameplate = { TargetArrowClassColor = false } },
	Picked = { Nameplate = { TargetArrowClassColor = true, TargetArrowColor = "White" } },
} }
sandbox:setupConfig(env.KkthnxUIDB)
local saved = env.KkthnxUIDB.profiles
check(saved.On.Nameplate.TargetArrowColor == "Class", "class color on becomes the Class choice")
check(saved.Off.Nameplate.TargetArrowColor == nil, "class color off stays gold by default")
check(saved.Picked.Nameplate.TargetArrowColor == "White", "a choice already made is kept")
for name, settings in pairs(saved) do
	check(not settings.Nameplate or settings.Nameplate.TargetArrowClassColor == nil, "the old switch is gone from " .. name)
end
check(C.Nameplate.TargetArrowColor == "Gold", "gold is the default")

local reaction = 2
K.UnitReactionIndex = function()
	return reaction
end
K.ClassColorRGB = function()
	return 0.1, 0.2, 0.3
end
local function Color(r, g, b)
	return {
		GetRGB = function()
			return r, g, b
		end,
	}
end
K.oUF = { objects = {}, colors = { reaction = { [2] = Color(0.8, 0, 0), [4] = Color(0.8, 0.7, 0), [5] = Color(0, 0.6, 0) } } }
sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/TargetArrows.lua")
local NP = sandbox:module("Nameplates")
NP.UpdateTargetHighlight = function() end

local plate = sandbox.newFrame(sandbox, "Frame")
plate.Health = sandbox.newFrame(sandbox, "StatusBar")
plate.unit, plate.isNamePlate, plate.__nameOnly, plate.__isTarget, plate.__previewTarget = "nameplate1", true, false, true, false
plate.Classification, plate.QuestIcon, plate.TargetArrows = false, false, false
NP.UpdateTargetArrows(plate)
K.oUF.objects[1] = plate
local arrows = plate.TargetArrows
local painted, writes = {}, 0
for _, side in ipairs({ "Left", "Right" }) do
	arrows[side].SetVertexColor = function(_, r, g, b)
		painted[side] = r .. "," .. g .. "," .. b
		writes = writes + 1
	end
end
local function Is(want, label)
	check(painted.Left == want and painted.Right == want, label .. ", got " .. tostring(painted.Left) .. " and " .. tostring(painted.Right))
end

C.Nameplate.TargetArrowColor = "White"
NP:RefreshTargetArrows()
Is("1,1,1", "white")
C.Nameplate.TargetArrowColor = "Class"
NP:RefreshTargetArrows()
Is("0.1,0.2,0.3", "your class color")
C.Nameplate.TargetArrowColor = "Reaction"
NP:RefreshTargetArrows()
Is("0.8,0,0", "a hostile target")
reaction = 4
NP.UpdateTargetArrows(plate)
Is("0.8,0.7,0", "the same plate turned neutral")
reaction = 5
NP.UpdateTargetArrows(plate)
Is("0,0.6,0", "a friendly target")
local before = writes
NP.UpdateTargetArrows(plate)
check(writes == before, "nothing is written while the color stays the same")
reaction = nil
NP.UpdateTargetArrows(plate)
Is("0.8,0,0", "a reaction the game hides reads hostile, like the health bar")
reaction, plate.__previewTarget = 5, true
NP.UpdateTargetArrows(plate)
Is("0.8,0,0", "the preview's target is an enemy")
C.Nameplate.TargetArrowColor = "Gold"
NP:RefreshTargetArrows()
Is("1,0.9,0.2", "and back to gold")
