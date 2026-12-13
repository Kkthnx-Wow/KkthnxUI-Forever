-- World map, the Cozy Sleeping Bag's quest chain: each faction is walked
-- through every quest with a fake quest log, and at each point the map must
-- show only the next hiding place, on the right zone, and nothing once the
-- bag is in hand.

sandbox:loadCore()
sandbox:load("Modules/WorldMap/Core.lua")

local env = sandbox.env
local done, inLog, bags, level = {}, {}, 0, 20
env.C_QuestLog = {
	IsQuestFlaggedCompleted = function(id)
		return done[id] == true
	end,
	IsOnQuest = function(id)
		return inLog[id] == true
	end,
}
env.C_Item = {
	GetItemCount = function()
		return bags
	end,
}
env.UnitLevel = function()
	return level
end

sandbox:load("Modules/WorldMap/SleepingBagTrail.lua")
local Module = sandbox:module("WorldMap")
check(type(Module.SleepingBagStep) == "function", "SleepingBagStep is exposed")
check(type(Module.SleepingBagPins) == "function", "SleepingBagPins is exposed")

local WESTFALL, BARRENS, STONETALON = 1436, 1413, 1442
local LOCH_MODAN, ARATHI, HILLSBRAD = 1432, 1417, 1424
local ALL_MAPS = { WESTFALL, BARRENS, STONETALON, LOCH_MODAN, ARATHI, HILLSBRAD, 1429 }

-- The maps that show a pin right now.
local function shown(faction)
	local maps = {}
	for _, mapID in ipairs(ALL_MAPS) do
		local list = Module.SleepingBagPins(mapID, faction)
		if list and #list > 0 then
			maps[#maps + 1] = mapID
			for _, pin in ipairs(list) do
				check(pin[1] > 0 and pin[1] < 1 and pin[2] > 0 and pin[2] < 1, "pin inside its map on " .. mapID)
				check(type(pin[3]) == "string" and pin[3] ~= "", "pin has a name on " .. mapID)
				check(type(pin[4]) == "string" and pin[4] ~= "", "pin says what to do on " .. mapID)
			end
		end
	end
	table.sort(maps)
	return table.concat(maps, ",")
end

local function reset()
	done, inLog, bags, level = {}, {}, 0, 20
end

-- { quest, maps while you still need to take it, maps while it is in your log }
local ALLIANCE = {
	{ 79008, WESTFALL, BARRENS },
	{ 79192, BARRENS, STONETALON },
	{ 79980, STONETALON, STONETALON },
	{ 79974, STONETALON, LOCH_MODAN },
	{ 79975, LOCH_MODAN, ARATHI .. "," .. HILLSBRAD },
	{ 79976, ARATHI .. "," .. HILLSBRAD, ARATHI .. "," .. HILLSBRAD },
}
local HORDE = {
	{ 79007, BARRENS, WESTFALL },
	{ 79192, WESTFALL, STONETALON },
	{ 79980, STONETALON, STONETALON },
	{ 79974, STONETALON, LOCH_MODAN },
	{ 79975, LOCH_MODAN, ARATHI .. "," .. HILLSBRAD },
	{ 79976, ARATHI .. "," .. HILLSBRAD, ARATHI .. "," .. HILLSBRAD },
}

local function walk(faction, chain)
	reset()
	for _, step in ipairs(chain) do
		local quest = step[1]
		local want = tostring(step[2])
		local got = shown(faction)
		check(got == want, format("%s, before %d: pin on %s, got %s", faction, quest, want, got))
		local _, turnIn = Module.SleepingBagStep(faction)
		check(turnIn == false, format("%s, before %d: a quest to take", faction, quest))

		inLog[quest] = true
		want = tostring(step[3])
		got = shown(faction)
		check(got == want, format("%s, on %d: pin on %s, got %s", faction, quest, want, got))
		_, turnIn = Module.SleepingBagStep(faction)
		check(turnIn == true, format("%s, on %d: a quest to hand in", faction, quest))

		inLog[quest] = nil
		done[quest] = true
	end
	check(shown(faction) == "", faction .. ": nothing once the last quest is done")
	check(Module.SleepingBagStep(faction) == nil, faction .. ": no step once the last quest is done")
end

walk("A", ALLIANCE)
walk("H", HORDE)

-- The bag in your bags (bought back, or on a character who did the chain
-- before) ends the trail too.
reset()
bags = 1
check(shown("A") == "", "nothing shows with the bag in your bags")

-- A faction with no chain shows nothing.
reset()
check(shown("N") == "", "a neutral character gets no pins")

-- Way pins (the Stonetalon path, the cart up Thoradin's Wall) never say to
-- take or hand in a quest; the quest objects next to them do.
reset()
done[79008], done[79192], done[79980], done[79974] = true, true, true, true
inLog[79975] = true
local actions = {}
for _, pin in ipairs(Module.SleepingBagPins(HILLSBRAD, "A")) do
	actions[pin[3]] = pin[5] or "way"
end
check(actions["Messenger Bag"] == "in", "the Messenger Bag is where Eagle's Fist is handed in")
check(actions["Fallen cart"] == "way", "the cart is only the way up")
reset()
done[79008] = true
inLog[79192] = true
actions = {}
for _, pin in ipairs(Module.SleepingBagPins(STONETALON, "A")) do
	actions[pin[3]] = pin[5] or "way"
end
check(actions["Pocket Litter"] == "in", "Stepping Stones is handed in at the Pocket Litter")
check(actions["Path into the hills"] == "way", "the path off the road is only the way in")

-- Below level 14 the first pin still shows, and says when the chain opens.
reset()
level = 10
local list = Module.SleepingBagPins(WESTFALL, "A")
check(list and list[1][4]:find("level 14", 1, true) ~= nil, "below level 14 the pin says the chain opens at 14")
level = 20
list = Module.SleepingBagPins(WESTFALL, "A")
check(list and list[1][4]:find("level 14", 1, true) == nil, "at level 14 or more it does not")

-- Horde get the coast warning on the way to Westfall, Alliance do not.
reset()
inLog[79007] = true
list = Module.SleepingBagPins(WESTFALL, "H")
check(list and list[1][4]:find("Grom'gol", 1, true) ~= nil, "Horde heading to Westfall are told to take the coast")
reset()
list = Module.SleepingBagPins(WESTFALL, "A")
check(list and list[1][4]:find("Grom'gol", 1, true) == nil, "Alliance starting in Westfall are not")
