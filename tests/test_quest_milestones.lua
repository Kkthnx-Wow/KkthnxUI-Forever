-- Objective progress in Milestones mode: a few check-ins sized to the objective.
local env = sandbox.env

local now = 0
env.GetTime = function()
	return now
end

local sent = {}
env.C_ChatInfo = {
	SendChatMessage = function(text)
		sent[#sent + 1] = text
	end,
	InChatMessagingLockdown = function()
		return false
	end,
}
env.IsInGroup = function(category)
	return category == nil
end
env.IsInRaid = function()
	return false
end
env.GetQuestLink = function()
	return "[Quest]"
end

-- One quest; each objective is { have, need }.
local objectives = {}
local complete = false
env.C_QuestLog = {
	GetNumQuestLogEntries = function()
		return 1
	end,
	GetInfo = function()
		return { questID = 100, isHeader = false }
	end,
	IsWorldQuest = function()
		return false
	end,
	IsComplete = function()
		return complete
	end,
	GetTitleForQuestID = function()
		return "Quest"
	end,
	GetQuestObjectives = function()
		local list = {}
		for i, o in ipairs(objectives) do
			list[i] = {
				numFulfilled = o[1],
				numRequired = o[2],
				finished = o[1] >= o[2],
				text = o[1] .. "/" .. o[2] .. " " .. (o.name or "Boars"),
			}
		end
		return list
	end,
}

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/QuestAnnounce.lua")
local Module = sandbox:module("QoL")
C.QoL.QuestProgress = "MILESTONE"
Module:SetupQuestAnnounce()

local function look()
	sandbox:fire("QUEST_LOG_UPDATE")
	sandbox:runTimers()
end

-- Each scenario starts from a fresh quest, as after abandoning and taking it again.
local function fresh(list)
	sandbox:fire("QUEST_REMOVED", 100)
	objectives = list
	complete = false
	sent = {}
	look() -- the first look only records
end

-- Walk one objective from 0 to need, one at a time; returns the counts told.
local function walk(need)
	fresh({ { 0, need } })
	local told = {}
	for have = 1, need do
		objectives[1][1] = have
		local before = #sent
		look()
		if #sent > before then
			told[#told + 1] = have
		end
	end
	return table.concat(told, ",")
end

now = 100 -- past the login settle window

do
	local got = walk(4)
	check(got == "2,4", "4 needed: told at 2 and 4, got " .. got)
end
do
	local got = walk(9)
	check(got == "3,6,9", "9 needed: told at 3, 6 and 9, got " .. got)
end
do
	local got = walk(20)
	check(got == "5,10,15,20", "20 needed: quarters, got " .. got)
end
do
	local got = walk(5)
	check(got == "3,5", "5 needed: halfway rounds up, got " .. got)
end
do
	local got = walk(2)
	check(got == "1,2", "2 needed: every step, got " .. got)
end
do
	local got = walk(1)
	check(got == "1", "1 needed: always told, got " .. got)
end

-- One look that jumps past a check-in says the current count once.
fresh({ { 0, 9 } })
objectives[1][1] = 4
look()
check(#sent == 1 and sent[1]:find("4/9", 1, true), "a jump from 0 to 4 of 9 is told once, as 4/9")
objectives[1][1] = 5
look()
check(#sent == 1, "5 of 9 is past the 3 already told, so nothing new")
objectives[1][1] = 8
look()
check(#sent == 2 and sent[2]:find("8/9", 1, true), "a jump past 6 is told as 8/9")

-- Losing items and getting them back does not repeat a milestone already told.
objectives[1][1] = 4
look()
objectives[1][1] = 6
look()
check(#sent == 2, "back up to 6 of 9 after a drop is not told again")
objectives[1][1] = 9
look()
check(#sent == 3 and sent[3]:find("9/9", 1, true), "reaching 9 of 9 after the drop is still told")

-- Each objective is paced on its own.
fresh({ { 0, 4, name = "Toes" }, { 0, 9 } })
objectives[1][1] = 2
objectives[2][1] = 2
look()
check(#sent == 1 and sent[1]:find("Toes", 1, true), "2 of 4 toes is told, 2 of 9 boars is not")

-- No usable total falls back to telling only a finished objective.
fresh({ { 0, 0 } })
objectives[1][1] = 1
look()
check(#sent == 1, "an objective without a total is told when it is done")

-- Steps made while the progress lines are off are not told later.
C.QoL.QuestProgress = "EVERY"
fresh({ { 0, 9 } })
C.QoL.QuestProgress = "OFF"
objectives[1][1] = 5
look()
C.QoL.QuestProgress = "EVERY"
look()
check(#sent == 0, "switched on again, it does not tell what happened while off")
objectives[1][1] = 6
look()
check(#sent == 1, "the next step is told")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
