-- An escort started by someone in the group is confirmed for you, but with Block
-- Shared Quests on only when a friend started it.
local env = sandbox.env
local confirmed = 0
local group = { party1 = "Ann Smith", party2 = "Bob-Realm", party3 = "Cid" }
env.ConfirmAcceptQuest = function()
	confirmed = confirmed + 1
end
env.StaticPopup_Hide = function() end
env.IsInRaid = function()
	return false
end
env.GetNumSubgroupMembers = function()
	return 3
end
env.GetNumGroupMembers = function()
	return 4
end
env.UnitName = function(unit)
	return group[unit]
end
env.UnitGUID = function(unit)
	return unit
end
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
local friends = { party1 = true }
K.IsKnownPlayer = function(guid)
	return friends[guid] == true
end
sandbox:load("Modules/Automation/Core.lua")
sandbox:load("Modules/Automation/Accept.lua")
local Auto = sandbox:module("Automation")
Auto.IsPaused = function()
	return false
end
Auto.ShouldAccept = function()
	return true
end
C.AutoQuest.Accept, C.AutoQuest.SharedQuests = true, true

local function Starts(name)
	confirmed = 0
	Auto:OnQuestAcceptConfirm("QUEST_ACCEPT_CONFIRM", name, "Escort", 7)
	return confirmed == 1
end
C.QoL.BlockInvites, C.QoL.BlockSharedQuests = true, true
check(Starts("Ann"), "a friend's escort is confirmed")
check(not Starts("Bob"), "a stranger's is left to you")
check(not Starts("Zed"), "so is one from a name not in the group")
group.party3 = "Ann Jones"
check(not Starts("Ann"), "two of that name and one a stranger: left to you")
C.QoL.BlockSharedQuests = false
check(Starts("Bob"), "with the block off anyone's is confirmed")
