-- A profile per talent group and the reputation switch.
local env = sandbox.env
local K, C, L = sandbox:loadCore()
sandbox:setupConfig({})

local function Is(got, want, label)
	check(got == want, label .. " (got " .. tostring(got) .. ", want " .. tostring(want) .. ")")
end

-- Profile per talent group

local group, fighting = 1, false
env.GetNumSpecGroups = function()
	return 2
end
env.C_SpecializationInfo = {
	GetActiveSpecGroup = function()
		return group
	end,
}
env.InCombatLockdown = function()
	return fighting
end
local later
K.DeferCombat = function(_, fn)
	later = fn
end
local asked
K.Confirm = function(text)
	asked = text
end
local lines = 0
K.Print = function()
	lines = lines + 1
end
local events = {}
local function Listen(module)
	module.RegisterEvent = function(_, event, fn)
		events[event] = fn
	end
end
sandbox:load("Core/SpecProfiles.lua")
local Spec = sandbox:module("SpecProfiles")
Listen(Spec)
Spec:OnEnable()
Is(asked, nil, "no assignment, no question")

local profiles = env.KkthnxUIDB.profiles
local home = K:GetActiveProfileName()
profiles.Healer, profiles.Tank = {}, {}
K:SetSpecProfile(1, home)
Is(asked, nil, "the active profile for the active group needs nothing")
K:SetSpecProfile(2, "Healer")
Is(asked, nil, "nor does the other group")

group = 2
events.ACTIVE_TALENT_GROUP_CHANGED()
check(asked and asked:find("Healer", 1, true), "a change of talents asks")
Is(K:GetPendingProfileName(), "Healer", "and the profile waits for the reload")
Is(lines, 0, "without a chat line on top")

group, asked = 1, nil
events.ACTIVE_TALENT_GROUP_CHANGED()
Is(asked, nil, "back before the reload, nothing to ask")
Is(K:GetPendingProfileName(), home, "and the profile stays")

group, fighting = 2, true
events.ACTIVE_TALENT_GROUP_CHANGED()
Is(asked, nil, "no window in a fight")
fighting = false
later()
check(asked ~= nil, "it comes after it")

-- Canceled, then back to a group without a profile of its own.
K:SetSpecProfile(1, nil)
group = 1
events.ACTIVE_TALENT_GROUP_CHANGED()
Is(K:GetPendingProfileName(), home, "a declined switch does not come with a later reload")
group = 2
events.ACTIVE_TALENT_GROUP_CHANGED()

K:SetProfile("Tank")
Is(K:GetSpecProfile(2), "Tank", "a profile picked by hand becomes the group's")
K:SetProfile(home)
K:DeleteProfile("Tank")
Is(K:GetSpecProfile(2), home, "and follows the next pick")
K:SetSpecProfile(1, "Healer")
K:DeleteProfile("Healer")
Is(K:GetSpecProfile(1), nil, "a deleted profile leaves its group")
K:SetSpecProfile(2, nil)
Is(next(env.KkthnxUIDB.specProfiles), nil, "nothing assigned, nothing saved")

-- Follow Reputation Gains

local watched, standing = 10, { [10] = 100, [20] = 100, [30] = 100 }
local function Faction(id)
	return standing[id] and { factionID = id, name = "F" .. id, currentStanding = standing[id] } or nil
end
env.C_Reputation = {
	GetWatchedFactionData = function()
		return Faction(watched)
	end,
	GetNumFactions = function()
		return 3
	end,
	GetFactionDataByIndex = function(index)
		return Faction(index * 10)
	end,
	GetFactionDataByID = Faction,
	SetWatchedFactionByID = function(id)
		watched = id
	end,
}
env.GetMaxLevelForPlayerExpansion = function()
	return 60
end
env.C_QuestLog.GetNumQuestLogEntries = function()
	return 0
end
env.UnitXP = function()
	return 10
end
env.UnitXPMax = function()
	return 100
end
C.ExpRep.Enable, C.ExpRep.FollowReputation = true, true
sandbox:load("Modules/Misc/ExpRep.lua")
local Bar = sandbox:module("ExpRep")
Listen(Bar)
Bar:OnEnable()
local function Earn(changes)
	for id, amount in pairs(changes) do
		standing[id] = (standing[id] or 0) + amount
		events.FACTION_STANDING_CHANGED(Bar, "FACTION_STANDING_CHANGED", id, standing[id])
	end
	sandbox:runTimers()
end
Earn({ [20] = 25 })
Is(watched, 20, "the bar follows a gain")
Earn({ [30] = -50 })
Is(watched, 20, "not a loss")
Earn({ [10] = 5, [20] = 5, [30] = 20 })
Is(watched, 30, "the largest gain wins")
Earn({ [10] = 5, [30] = 5 })
Is(watched, 30, "and a tie keeps the one shown")
Earn({ [40] = -10 })
Is(watched, 30, "an unknown first change is not taken for a gain")
Earn({ [40] = 10 })
Is(watched, 40, "the next one is")
C.ExpRep.FollowReputation = false
Earn({ [20] = 500 })
Is(watched, 40, "off, nothing changes")
C.ExpRep.FollowReputation = true
Earn({ [10] = 5 })
Is(watched, 10, "on again without a reload")
