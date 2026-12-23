-- The combo points over the target's plate (Nameplates/TargetPower.lua). They
-- follow the target's side: a duel starts and ends without a new target.
local env = sandbox.env
env.UnitClass = function()
	return "Rogue", "ROGUE", 4
end
env.UnitClassBase = function()
	return "ROGUE"
end
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.Class = "ROGUE"
C.Nameplate.TargetPower = true

local hostile, points = false, 3
env.UnitExists = function()
	return true
end
env.UnitCanAttack = function()
	return hostile
end
env.UnitPower = function()
	return points
end
env.GetComboPoints = env.UnitPower
env.UnitPowerMax = function()
	return 5
end
local plate = env.CreateFrame("Frame", nil, env.UIParent)
env.C_NamePlate = {
	GetNamePlateForUnit = function()
		return plate
	end,
}
sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/TargetPower.lua")
local NP = sandbox:module("Nameplates")
NP:SetupTargetPower()
local row = env.KKUI_NamePlateTargetPower
check(row and not row:IsShown(), "no row over a friend")
hostile = true
sandbox:fire("UNIT_FACTION", "target")
check(row:IsShown() and row:GetParent() == plate, "a duel brings the row without a new target")
hostile = false
sandbox:fire("UNIT_FACTION", "target")
check(not row:IsShown(), "and its end takes it away")
check(#sandbox.errors == 0, "no errors")
