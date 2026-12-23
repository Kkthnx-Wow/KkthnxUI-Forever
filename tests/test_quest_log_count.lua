-- The quest log's "Quests: 29/40" is centered in its box, once, and never in combat.
local env = sandbox.env
local moves = {}
env.QuestLogCount = {}
env.QuestLogQuestCount = {
	ClearAllPoints = function()
		check(not sandbox.inCombat, "the text is not moved in combat")
		moves = {}
	end,
	SetPoint = function(_, ...)
		check(not sandbox.inCombat, "nor anchored")
		moves[#moves + 1] = { ... }
	end,
}
env.C_AddOns = {
	IsAddOnLoaded = function()
		return false
	end,
}

local function load()
	moves = {}
	sandbox:load("Core/BlizzardFixes.lua")
	return sandbox.frames[#sandbox.frames]
end

local loader = load()
loader.__scripts.OnEvent(loader, "PLAYER_LOGIN")
check(#moves == 1 and moves[1][1] == "CENTER" and moves[1][2] == env.QuestLogCount and moves[1][4] == -2.5 and moves[1][5] == 0, "the count sits in the middle of its box after login")
check(loader.__scripts.OnEvent == nil, "and nothing keeps listening")

sandbox.inCombat = true
loader = load()
loader.__scripts.OnEvent(loader, "PLAYER_LOGIN")
check(#moves == 0, "after a reload in combat it waits")
sandbox.inCombat = false
loader.__scripts.OnEvent(loader, "PLAYER_REGEN_ENABLED")
check(#moves == 1 and loader.__scripts.OnEvent == nil, "and moves when the fight ends")

env.QuestLogCount = false
loader = load()
loader.__scripts.OnEvent(loader, "PLAYER_LOGIN")
check(#moves == 0 and #sandbox.errors == 0, "without the quest log there is nothing to do and no error")
