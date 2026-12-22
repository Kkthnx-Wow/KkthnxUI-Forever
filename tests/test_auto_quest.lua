-- Auto quest rules (Automation/Quest.lua): what gets accepted and handed in,
-- the pause for a whole NPC visit, and quests left to the player.

local env = sandbox.env
local shift = false
local inLog = { [100] = 1, [101] = 2 }
local repeatable = {}
env.IsShiftKeyDown = function() return shift end
local npc = "Creature-0-0-0-0-100-0"
env.UnitGUID = function(unit) if unit == "npc" then return npc end end
env.IsControlKeyDown = function() return false end
env.IsAltKeyDown = function() return false end
env.QuestIsDaily = nil -- not on this client
env.QuestIsWeekly = nil
env.C_QuestLog = {
	IsRepeatableQuest = function(id) return repeatable[id] or false end,
	GetLogIndexForQuestID = function(id) return inLog[id] end,
	IsOnQuest = function(id) return inLog[id] ~= nil end,
	IsWorldQuest = function() return false end,
	IsQuestTrivial = function() return false end,
	GetNumQuestLogEntries = function() return 5, 5 end,
	GetMaxNumQuestsCanAccept = function() return 25 end,
}

for _, name in ipairs({ "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_ITEM_MAX_COUNT", "ERR_QUEST_FAILED_BAG_FULL_S", "ERR_QUEST_FAILED_MAX_COUNT_S", "ERR_QUEST_FAILED_NOT_ENOUGH_MONEY", "ERR_QUEST_FAILED_MISSING_ITEMS", "ERR_QUEST_LOG_FULL", "ERR_QUEST_FAILED_S", "ERR_QUEST_FAILED_LOW_LEVEL", "ERR_QUEST_FAILED_TOO_MANY_DAILY_QUESTS_I" }) do
	env[name] = name .. " %s"
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/Automation/Core.lua")
sandbox:load("Modules/Automation/Quest.lua")
local Auto = sandbox:module("Automation")
C.AutoQuest.Accept, C.AutoQuest.TurnIn, C.AutoQuest.Repeatable = true, true, false
C.AutoQuest.PauseKey = "SHIFT"

check(Auto:IsRepeatable(300) == false, "no QuestIsDaily on the client does not break the repeatable test")
check(Auto:ShouldAccept(300) == true, "a plain quest is accepted")
repeatable[301] = true
check(Auto:ShouldAccept(301) == false, "a repeatable quest is not, with Repeatable off")
check(Auto:ShouldTurnIn(100) == true, "a quest in your log is handed in")
check(Auto:ShouldTurnIn(999) == false, "a turn-in never in your log (a cloth donation) waits for Repeatable")
C.AutoQuest.Repeatable = true
check(Auto:ShouldTurnIn(999) == true, "and goes in with Repeatable on")
C.AutoQuest.Repeatable = false

Auto:LeaveToPlayer(101)
check(Auto:ShouldTurnIn(101) == false, "a quest left to you is not picked again")
Auto:ForgetQuest(101)
check(Auto:ShouldTurnIn(101) == true, "until it is handed in or accepted")

shift = true
check(Auto:CanAutomate(true) == false, "holding the key at the NPC pauses")
shift = false
check(Auto:CanAutomate(true) == false, "letting go mid-visit stays paused")
check(Auto:IsPaused() == true, "for the whole visit")

-- A pause belongs to the NPC it began at.
npc = "Creature-0-0-0-0-100-0"
shift = true
check(Auto:CanAutomate(true) == false, "paused at the first NPC")
shift = false
check(Auto:CanAutomate(true) == false, "still paused at the same NPC after letting go")
npc = "Creature-0-0-0-0-200-0"
check(Auto:CanAutomate(true) == true, "a different NPC opened without the key is not paused")

-- ---------------------------------------------------------------------------
-- Quests left to you (QuestExceptions.lua)
-- ---------------------------------------------------------------------------
npc = "Creature-0-0-0-0-300-0"
shift = false
sandbox:load("Modules/Automation/QuestExceptions.lua")
local FIGHT, CHOICE, REP, MOUNT = 1, 5283, 1367, 95511
for id, kind in pairs(Auto.RiskyQuests) do
	if kind == "fight" then
		FIGHT = id
		break
	end
end
for _, id in ipairs({ FIGHT, CHOICE, REP, MOUNT }) do
	inLog[id] = 3
end
check(C.AutoQuest.SkipRisky == true, "risky quests are left to you by default")
check(not Auto:ShouldAccept(FIGHT), "an escort is not accepted for you")
check(Auto:ShouldAccept(FIGHT, nil, nil, nil, true), "one a party member already started is")
check(Auto:ShouldTurnIn(FIGHT), "a finished escort is handed in")
check(not Auto:ShouldAccept(CHOICE), "a one-way choice is not accepted")
check(not Auto:ShouldTurnIn(CHOICE), "nor handed in")
check(Auto:ShouldAccept(REP) and not Auto:ShouldTurnIn(REP), "a quest that costs reputation is only stopped at the hand in")
check(Auto:ShouldAccept(MOUNT) and not Auto:ShouldTurnIn(MOUNT), "a mount is picked by you")

local lines = 0
K.Print = function()
	lines = lines + 1
end
Auto:NoteRisk(CHOICE, "accept")
Auto:NoteRisk(CHOICE, "accept")
check(lines == 1, "the reason is said once, got " .. lines)
Auto:NoteRisk(300, "accept")
check(lines == 1, "and never for an ordinary quest")

C.AutoQuest.SkipRisky = false
check(Auto:ShouldAccept(FIGHT) and Auto:ShouldAccept(CHOICE) and Auto:ShouldTurnIn(CHOICE) and Auto:ShouldTurnIn(MOUNT), "with the option off all of them are automated")
C.AutoQuest.SkipRisky = true

for id, kind in pairs(Auto.RiskyQuests) do
	check(type(id) == "number" and (kind == "fight" or kind == "choice" or kind == "rep" or kind == "mount"), "every entry has a known kind: " .. tostring(id))
end

-- ---------------------------------------------------------------------------
-- On and off without a reload
-- ---------------------------------------------------------------------------
C.AutoQuest.Enable = true
Auto:SetupQuests()
C.AutoQuest.Enable = false
sandbox:runTimers()
check(not Auto:IsFeatureRunning("AutoQuest"), "switched off within the first second it never starts")
C.AutoQuest.Enable = true
Auto:SetupQuests()
sandbox:runTimers()
check(Auto:IsFeatureRunning("AutoQuest"), "switched on it starts")
C.AutoQuest.Enable = false
Auto:SetupQuests()
check(not Auto:IsFeatureRunning("AutoQuest"), "switched off it stops")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
