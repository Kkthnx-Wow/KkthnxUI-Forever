-- The quest marker reads a unit's tooltip outside instances. That is the slow
-- part, so players, who carry no quest objectives, are left out of it, and a
-- creature is read once until quest progress moves.
local env = sandbox.env

env.Enum = { TooltipDataLineType = { QuestTitle = 1, QuestPlayer = 2, QuestObjective = 3 } }
env.C_QuestLog = {
	GetNumQuestLogEntries = function()
		return 0
	end,
	GetQuestObjectives = function() end,
}
env.IsInInstance = function()
	return false
end

local units = {
	player = { guid = "Player-1-00000001", player = true },
	nameplate1 = { guid = "Creature-0-1-0-1-448-0000000001", player = false },
	nameplate2 = { guid = "Player-1-00000002", player = true },
}
env.UnitGUID = function(unit)
	return units[unit].guid
end
env.UnitIsPlayer = function(unit)
	return units[unit].player
end

-- Every unit's tooltip has an open objective, so a marker on a player would show.
local reads = {}
env.C_TooltipInfo = {
	GetUnit = function(unit)
		reads[unit] = (reads[unit] or 0) + 1
		return { lines = { { type = 3, leftText = "Kobolds slain: 3/7", completed = false } } }
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C.Nameplate.ShowQuestIcon = true
C.Nameplate.QuestProgressFormat = "Completed"
C.Nameplate.QuestProgressOnTarget = false
K.oUF = { objects = {} }
K.Questie = {
	OwnsNameplateIcons = function()
		return false
	end,
	OnUpdate = function() end,
}

sandbox:load("Modules/Nameplates/Core.lua")
sandbox:load("Modules/Nameplates/Quest.lua")
local Module = K:GetModule("Nameplates")
Module.UpdateTargetArrows = function() end

local function NewPlate(unit)
	local plate = sandbox.newFrame(sandbox, "Button")
	plate.unit = unit
	plate.isNamePlate = true
	plate.IsVisible = function()
		return true
	end
	plate.QuestIcon = sandbox.newFrame(sandbox, "Texture")
	plate.QuestIcon.__shown = false
	plate.QuestCount = sandbox.newFrame(sandbox, "FontString")
	plate.QuestCount.SetText = function(self, text)
		self.text = text
	end
	K.oUF.objects[#K.oUF.objects + 1] = plate
	return plate
end

local mob, player = NewPlate("nameplate1"), NewPlate("nameplate2")
for _ = 1, 3 do
	Module.UpdateQuest(mob)
	Module.UpdateQuest(player)
end
check(reads.nameplate1 == 1, "a creature's tooltip is read once")
check(mob.QuestIcon.__shown == true and mob.QuestCount.text == "3/7", "a quest creature shows its marker and count")
check(reads.nameplate2 == nil, "a player's tooltip is not read")
check(player.QuestIcon.__shown == false, "a player shows no quest marker")

-- Quest progress reads every plate again, the players still left out.
Module:RefreshQuestOptions()
check(reads.nameplate1 == 2, "quest progress reads the creature again")
check(reads.nameplate2 == nil, "quest progress does not read a player")
