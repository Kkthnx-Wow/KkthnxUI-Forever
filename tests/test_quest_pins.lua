-- Quest pins: which quests show on the map, how they share pins, what
-- QuestieDB adds, and when they stay away.

local K, C = sandbox:loadCore()
sandbox:setupConfig()
local env = sandbox.env

local ELWYNN = 1429
local done, active, level = {}, {}, 10
local requests, spells = {}, {}
env.UnitLevel = function()
	return level
end
env.UnitRace = function()
	return "Human", "Human", 1
end
env.UnitClass = function()
	return "Mage", "MAGE", 8
end
env.UnitQuestTrivialLevelRange = function()
	return 6
end
env.GetProfessions = function()
	return 4
end
env.GetProfessionInfo = function()
	return "Blacksmithing", 1, 60, 75, 1, 0, 164
end
env.C_QuestLog = {
	IsQuestFlaggedCompleted = function(id)
		return done[id] == true
	end,
	IsOnQuest = function(id)
		return active[id] == true
	end,
	GetTitleForQuestID = function(id)
		return id ~= 1 and "Quest " .. id or nil
	end,
	RequestLoadQuestByID = function(id)
		requests[id] = (requests[id] or 0) + 1
	end,
}
local offered = {}
env.C_QuestLine = {
	GetAvailableQuestLines = function()
		return offered
	end,
}
local AREAS = { [12] = "Elwynn Forest", [14] = "Durotar" }
env.C_Map = {
	GetMapInfo = function(id)
		return id == ELWYNN and { name = "Elwynn Forest", mapType = 3 } or { name = "Durotar", mapType = 3 }
	end,
	GetAreaInfo = function(id)
		return AREAS[id]
	end,
}

-- The sandbox makes up globals it does not know, so these two are really absent.
env.Questie, env.GetLibQuestieDB = false, false

sandbox:load("Modules/WorldMap/Core.lua")

-- The generated file: every line has the shape the reader expects.
sandbox:load("Modules/WorldMap/QuestPinData.lua")
local M = sandbox:module("WorldMap")
local givers, quests, bad, ids = 0, 0, {}, {}
for mapID, text in pairs(M.QuestGivers) do
	check(type(mapID) == "number", "maps are numbers")
	for line in text:gmatch("[^\n]+") do
		if line:sub(1, 1) == "@" then
			local x, y, side, name = line:match("^@(%S+) (%S+) ([AHN]) (.+)$")
			x, y = tonumber(x), tonumber(y)
			givers = givers + 1
			if not (x and y and name and x > 0 and x < 1 and y > 0 and y < 1) then
				bad[#bad + 1] = line
			end
		else
			local id = line:match("^(%d+) %d+ %d+ [*AH%dah]+ [*%u%d]+ %d+ [-,%d]+ [-,%d]+$")
			quests = quests + 1
			ids[tonumber(id) or 0] = true
			if not id then
				bad[#bad + 1] = line
			end
		end
	end
end
check(#bad == 0, "every line is a giver or a quest: " .. table.concat(bad, " / ", 1, math.min(#bad, 5)))
check(givers > 900 and quests > 2300, "givers and quests: " .. givers .. ", " .. quests)
local id, openCount, twice, open = 0, 0, 0, {}
for step in M.OpenQuests:gmatch("%d+") do
	id = id + tonumber(step)
	openCount = openCount + 1
	open[id] = true
	twice = twice + (ids[id] and 1 or 0)
end
for _, number in ipairs({ 78124, 7807, 81730, 81786, 7905 }) do
	check(not open[number], "a hand-in, a season's quest or the Faire is not open: " .. number)
end
check(open[86613] and open[3632], "quests known to be on Forever stay open")
check(openCount > 2000 and twice == 0, "open quests without a giver are not among the placed ones")

-- A small map of our own.
M.QuestGivers = {
	[ELWYNN] = [[
@0.1000 0.1000 A Marshal
1 1 8 * * 0 - -
2 11 11 * * 0 - -
3 1 2 * * 0 - -
4 1 8 H * 0 - -
5 1 8 2 * 0 - -
6 1 8 1a * 0 - -
7 1 8 * WARRIOR 0 - -
8 1 8 * MAGE 0 - -
9 1 8 * 164 0 - -
10 1 8 * 165 0 - -
@0.1100 0.1100 N Beside
11 1 8 * * 0 100,101 -
12 1 8 * * 0 - 102
80000 1 8 * * 200 - -
1 1 8 * * 0 - -
@0.5000 0.5000 H Grunt
13 1 8 * * 0 - -
@0.7000 0.7000 A Alone
14 1 8 * * 0 - -
]],
}
M.OpenQuests = "20 1 1 1 1 1 1 1 1 1"

env.C_SpellBook = {
	IsSpellKnown = function(id)
		return spells[id] == true
	end,
}
sandbox:load("Modules/WorldMap/QuestieData.lua")
env.MapUtil = {
	IsChildMapCached = function(child)
		return child == 2
	end,
}
sandbox:load("Modules/WorldMap/QuestPins.lua")

local function Shown(mapID)
	local set, groups = {}, M.QuestPins(mapID or ELWYNN, "A")
	for _, group in ipairs(groups) do
		for _, giver in ipairs(group.givers) do
			for _, quest in ipairs(giver.quests) do
				set[quest.id] = { quest = quest, giver = giver, group = group }
			end
		end
	end
	return set, groups
end

local seen, groups = Shown()
check(seen[1], "a plain quest shows")
check(not seen[2], "one above your level does not")
check(not seen[3], "a low-level one does not")
check(not seen[4] and not seen[5], "another side's or race's does not")
check(seen[6], "one for your race does")
check(not seen[7] and seen[8], "only your class's quests")
check(seen[9] and not seen[10], "only your professions' quests")
check(not seen[11], "a quest later in a chain waits")
check(seen[12] and seen[12].quest.unsure, "a possible earlier quest only marks it")
check(seen[1] and not seen[1].quest.unsure, "others are not marked")
check(not seen[13], "the other side's giver stays away")
check(#groups == 2, "givers side by side share a pin")
check(seen[1].group == seen[80000].group and seen[1].group.count == 6, "with all their quests counted")
check(seen[80000].group.new and not seen[14].group.new, "a pin with a Forever quest is gold")

done[101], done[102] = true, true
seen = Shown()
check(seen[11], "one of the earlier quests is enough")
check(seen[12] and not seen[12].quest.unsure, "and the mark goes once it is done")
done[1], active[14], active[200] = true, true, true
seen = Shown()
check(not seen[1] and not seen[14], "done quests and those in the log go")
check(not seen[80000], "so does one whose next quest you have")
done, active = {}, {}

C.WorldMap.TravelQuestsLow = true
check(Shown()[3], "low-level quests with their option")
C.WorldMap.TravelQuestsLow = false
C.WorldMap.TravelQuestsNew = true
seen = Shown()
check(seen[80000] and not seen[1], "new quests only")
C.WorldMap.TravelQuestsNew = false

offered = { { questID = 14 } }
check(not Shown()[14], "a quest the game pins itself is left to it")
offered = { { questID = 14, isHidden = true }, { questID = 1, isLocalStory = true }, { questID = 6, startMapID = 1 }, { questID = 8, startMapID = 2 } }
seen = Shown()
check(seen[14] and seen[1] and seen[6], "unless the game holds it back")
check(not seen[8], "one that starts on a map inside this one is the game's too")
offered = {}

M.QuestTitle(1)
M.QuestTitle(1)
check(requests[1] == 1, "a title is asked for once")

-- Questie draws the same quests.
env.Questie = { db = { profile = { enabled = true, enableMapIcons = true, enableAvailable = true } } }
check(#M.QuestPins(ELWYNN, "A") == 0, "nothing while Questie shows its own")
env.Questie.db.profile.enableAvailable = false
check(Shown()[1], "back once Questie's are off")
env.Questie = false

-- QuestieDB: its rules replace ours and its givers fill the gaps.
local DB = {
	Quest = {
		[1] = { requiredLevel = 1, questLevel = 8, requiredClasses = 1 },
		[12] = { requiredLevel = 1, questLevel = 8, preQuestGroup = { 300, -301 } },
		[20] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } } },
		[21] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, specialFlags = 1 },
		[22] = { requiredLevel = 1, questLevel = 8, startedBy = { [2] = { 600 } } },
		[23] = { requiredLevel = 1, questLevel = 8, startedBy = { { 501 } } },
		[24] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, requiredRaces = 2 },
		[25] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, requiredSkill = { 164, 75 } },
		[26] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, exclusiveTo = { 400 } },
		[27] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, preQuestSingle = { 402, 403 } },
		[28] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, requiredSpecialization = 202 },
		[29] = { requiredLevel = 1, questLevel = 8, startedBy = { { 500 } }, requiredSpecialization = 9787 },
	},
	Npc = {
		[500] = { name = "Added", friendlyToFaction = "A", spawns = { [12] = { { 30, 30 } } } },
		[501] = { name = "Enemy", friendlyToFaction = "H", spawns = { [12] = { { 30, 30 } } } },
	},
	Object = {
		[600] = { name = "Poster", spawns = { [12] = { { 40, 80 } }, [14] = { { -1, -1 } } } },
	},
}
local function Entity(rows)
	return {
		Get = function(number, field)
			return rows[number] and rows[number][field]
		end,
		Exists = function(number)
			return rows[number] ~= nil
		end,
	}
end
env.GetLibQuestieDB = function(contract, name)
	check(contract == 7 and name == "KkthnxUI", "asks for the contract it was written for")
	return { Quest = Entity(DB.Quest), Npc = Entity(DB.Npc), Object = Entity(DB.Object) }
end
local refreshed = 0
M.RefreshTravelPins = function()
	refreshed = refreshed + 1
end
M.ResetQuestieDB()
M.ResetQuestPins()
Shown()
sandbox:runTimers()
check(refreshed == 1, "the map is redrawn once when the givers are read")
seen = Shown()
check(not seen[1], "QuestieDB knows a class we do not")
check(not seen[12], "and the earlier quests")
check(seen[20] and seen[20].giver.name == "Added" and seen[20].group.x == 0.3, "a giver from QuestieDB")
check(seen[22] and seen[22].giver.name == "Poster", "an object from QuestieDB")
check(not seen[21], "repeatable quests stay away")
check(not seen[23] and not seen[24], "the other side's and race's too")
check(not seen[25], "too little skill")
check(seen[26] and not seen[27], "earlier quests missing")
check(seen[28] and not seen[29], "before you choose a specialty")
spells[20222], spells[9787] = true, true
seen = Shown()
check(not seen[28] and seen[29], "and after")
done[300], done[301], done[400], done[403] = true, true, true, true
seen = Shown()
check(seen[12] and not seen[12].quest.unsure, "all earlier quests done")
check(not seen[26], "an exclusive one is done")
check(seen[27], "any one of several is enough")
check(#(Shown(1411)) == 0, "an instance spot is no pin")
done = {}

-- One that fails while the map is drawn is dropped, and our own pins stay.
DB.Quest[14] = { requiredLevel = "?" }
seen = Shown()
check(seen[14] and seen[1] and not seen[20], "our own quests without QuestieDB")
DB.Quest[14] = nil

-- A broken or older QuestieDB costs nothing but its extras.
env.GetLibQuestieDB = function()
	error("no")
end
M.ResetQuestieDB()
M.ResetQuestPins()
check(Shown()[1], "a QuestieDB that errors is ignored")
