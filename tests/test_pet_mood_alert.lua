-- Pet mood alert (QoL/PetMood.lua): one line in the middle of the screen when a
-- hunter's pet drops to Unhappy, with the damage it now does. It must stay
-- quiet the rest of the time: nothing at login, on a reload or a pet swap,
-- nothing when the mood goes up, nothing in combat (it waits for the fight to
-- end, and only if the pet is still that unhappy), and the same mood at most
-- once every ten minutes.

local env = sandbox.env

local pet = { happiness = nil, damage = 100 }
env.C_PetInfo = {
	GetPetHappiness = function()
		return pet.happiness, pet.damage, 0
	end,
}
env.UnitExists = function(unit)
	return unit == "pet" and pet.happiness ~= nil
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/PetMood.lua")
local Module = sandbox:module("QoL")
local C = env.KkthnxUI[2]
check(C.QoL.PetMoodAlert == true, "on by default")
check(C.QoL.PetMoodContent == false, "Content warnings off by default")
check(type(Module.SetupPetMoodAlert) == "function", "the feature is reachable")

local shown = {}
local function start(class)
	K.Class = class
	Module:StopFeature("PetMoodAlert")
	if Module.StopPetMoodAlert then
		Module:StopPetMoodAlert()
	end
	Module:StartFeature("PetMoodAlert", Module.SetupPetMoodAlert)
	local alert = Module.alerts and Module.alerts.PetMoodAlert
	if alert then
		alert.Flash = function(_, text)
			shown[#shown + 1] = text
		end
	end
	return alert
end

local function count()
	return #shown
end

local function mood(happiness, damage)
	pet.happiness, pet.damage = happiness, damage or pet.damage
	sandbox:fire("UNIT_HAPPINESS", "pet")
end

-- Not a hunter: nothing is built and nothing is said.
pet.happiness = 3
check(start("WARRIOR") == nil, "no alert for other classes")
mood(1, 75)
check(count() == 0, "other classes never warn")

-- Hunter logs in with an unhappy pet: the state is learned, not announced.
pet.happiness, pet.damage = 1, 75
check(start("HUNTER") ~= nil, "a hunter gets the alert")
sandbox:fire("PLAYER_ENTERING_WORLD")
check(count() == 0, "nothing at login, even with an unhappy pet")

-- Feeding raises the mood: silence.
mood(2, 100)
mood(3, 125)
check(count() == 0, "a mood going up says nothing")

-- Happy to Content: silent by default.
mood(2, 100)
check(count() == 0, "Content says nothing unless asked for")

-- Content to Unhappy: one line, with the damage the game reports.
mood(1, 75)
check(count() == 1, "dropping to Unhappy warns once")
check(shown[1] and shown[1]:find("75"), "the warning carries the damage: " .. tostring(shown[1]))

-- Fed and unhappy again within ten minutes: still quiet.
mood(2, 100)
sandbox.clock = sandbox.clock + 120
mood(1, 75)
check(count() == 1, "the same mood warns at most once every ten minutes")

-- Past the ten minutes it may warn again.
mood(2, 100)
sandbox.clock = sandbox.clock + 600
mood(1, 75)
check(count() == 2, "after ten minutes it can warn again")

-- A drop in combat waits for the fight to end.
mood(2, 100)
sandbox.clock = sandbox.clock + 700
sandbox.inCombat = true
mood(1, 75)
check(count() == 2, "nothing in combat")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(count() == 3, "the held warning shows when combat ends")
sandbox:fire("PLAYER_REGEN_ENABLED")
check(count() == 3, "and only once")

-- Held in combat, but fed before the fight ended: dropped.
mood(2, 100)
sandbox.clock = sandbox.clock + 700
sandbox.inCombat = true
mood(1, 75)
mood(2, 100)
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(count() == 3, "a held warning is dropped once the pet is fed")

-- A new pet comes in unhappy: learned silently, like at login.
sandbox.clock = sandbox.clock + 700
pet.happiness = nil
sandbox:fire("UNIT_PET", "player")
pet.happiness, pet.damage = 1, 75
sandbox:fire("UNIT_PET", "player")
mood(1, 75)
check(count() == 3, "calling or swapping a pet says nothing")

-- UNIT_PET for the pet itself is not a pet change: the drop still warns.
sandbox.clock = sandbox.clock + 700
mood(2, 100)
sandbox:fire("UNIT_PET", "pet")
mood(1, 75)
check(count() == 4, "UNIT_PET for the pet does not reset the mood")

-- Content warnings when switched on.
C.QoL.PetMoodContent = true
mood(3, 125)
mood(2, 100)
check(count() == 5, "with the option on, Content warns too")
C.QoL.PetMoodContent = false

-- Switched off: quiet, and the text is cleared.
Module:StopFeature("PetMoodAlert")
Module:StopPetMoodAlert()
mood(3, 125)
sandbox.clock = sandbox.clock + 700
mood(1, 75)
check(count() == 5, "switched off, it says nothing")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
