--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/SleepingBagTrail.lua
	Purpose:
		The quest chain that rewards the Cozy Sleeping Bag, a trail of hidden
		notes across both continents. TravelPins.lua asks this file which pins to
		show and shows only the next hiding place, picked from the quests you
		have finished or have in your log. Once you have the bag, or have done
		the last quest, nothing shows.

		Every quest starts and ends at an object, so a step is "go to the next
		hiding place". Alliance start in Westfall, Horde in the Barrens, and each
		then goes to the other one. From there the chain is the same for both.

		Positions are the quest objects as thott.bot's community data, Wowhead's
		Forever guide and the WoW Forever Bots server all place them, in uiMap
		0-1 space. The cart up Thoradin's Wall is no quest object: its spot is
		where a player stood on it in game (2026-12-13), world -619.5, -1735.0.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("WorldMap")

local _G = _G
local ipairs = ipairs

local BAG_ITEM = 211527
local START_LEVEL = 14

-- uiMapIDs
local WESTFALL, BARRENS, STONETALON = 1436, 1413, 1442
local LOCH_MODAN, ARATHI, HILLSBRAD = 1432, 1417, 1424

-- Each spot is one or more pins { mapID, x, y, name, note, way }. note is what
-- to do there, shown in the pin's tooltip. way marks a pin that only shows the
-- way to the quest object: no quest is taken or handed in there.
local SPOTS = {
	westfall = {
		{ WESTFALL, 0.374, 0.506, L["Burned-Out Remains"], L["In the wrecked cart at the Alexston Farmstead."] },
	},
	barrens = {
		{ BARRENS, 0.464, 0.739, L["Burned-Out Remains"], L["In the rubble of a burnt tower south of Camp Taurajo."] },
	},
	litter = {
		{ STONETALON, 0.407, 0.524, L["Pocket Litter"], L["On a crate by the tent in an abandoned camp."] },
		{ STONETALON, 0.509, 0.523, L["Path into the hills"], L["Leave the road here and follow the path west to the abandoned camp."], true },
	},
	mound = {
		{ STONETALON, 0.396, 0.499, L["Mound of Dirt"], L["On a ledge just north of the abandoned camp. Drop down carefully from the camp's northern edge."] },
	},
	figurine = {
		{ LOCH_MODAN, 0.494, 0.129, L["Carved Figurine"], L["On a carved head just below the top of the Stonewrought Dam, on the Wetlands side. Step off slowly. Below is a river: climb out on its west bank before the waterfall."] },
	},
	bag = {
		{ ARATHI, 0.224, 0.242, L["Messenger Bag"], L["In a hidden camp on top of Thoradin's Wall. Climb up from the fallen cart on the Hillsbrad side."] },
		{ HILLSBRAD, 0.856, 0.522, L["Messenger Bag"], L["In a hidden camp on top of Thoradin's Wall. Climb up from the fallen cart nearby."] },
		{ HILLSBRAD, 0.876, 0.478, L["Fallen cart"], L["Climb the cart and its ladder onto Thoradin's Wall, then the rocks to the hidden camp."], true },
		{ ARATHI, 0.241, 0.203, L["Fallen cart"], L["Climb the cart and its ladder onto Thoradin's Wall, then the rocks to the hidden camp."], true },
	},
}

-- The chain in order, per faction: each quest, where you take it and where
-- you hand it in. The first quest's plank sits by the remains you hand it in
-- at, so Stepping Stones starts at that same spot.
local CHAINS = {
	A = {
		{ quest = 79008, from = "westfall", to = "barrens" },
		{ quest = 79192, from = "barrens", to = "litter" },
		{ quest = 79980, from = "litter", to = "mound" },
		{ quest = 79974, from = "mound", to = "figurine" },
		{ quest = 79975, from = "figurine", to = "bag" },
		{ quest = 79976, from = "bag", to = "bag" },
	},
	H = {
		{ quest = 79007, from = "barrens", to = "westfall" },
		{ quest = 79192, from = "westfall", to = "litter" },
		{ quest = 79980, from = "litter", to = "mound" },
		{ quest = 79974, from = "mound", to = "figurine" },
		{ quest = 79975, from = "figurine", to = "bag" },
		{ quest = 79976, from = "bag", to = "bag" },
	},
}

-- A few warnings only one side needs, by spot, shown when that spot is next.
local SIDE_NOTES = {
	A = {
		litter = L["Come in from Ashenvale by the Talondeep Path: the way in from the Barrens passes Honor's Stand, a Horde camp."],
	},
	H = {
		westfall = L["From Grom'gol, swim north along Stranglethorn's west coast: it keeps you out of Duskwood."],
		figurine = L["Dwarf guards (level 30) stand on the dam and in the pass to it. Come at level 27 or later."],
	},
}

local function Completed(questID)
	local log = _G.C_QuestLog
	return log and log.IsQuestFlaggedCompleted and log.IsQuestFlaggedCompleted(questID) or false
end

local function OnQuest(questID)
	local log = _G.C_QuestLog
	if log and log.IsOnQuest then
		return log.IsOnQuest(questID) or false
	end
	local index = log and log.GetLogIndexForQuestID and log.GetLogIndexForQuestID(questID)
	return index ~= nil and index > 0
end

local function HasBag()
	local items = _G.C_Item
	local count = items and items.GetItemCount and items.GetItemCount(BAG_ITEM, true)
	return (count or 0) > 0
end

-- The step you are on: the spot to go to and whether you hand a quest in
-- there (true) or take one (false). nil once the chain is done.
function Module.SleepingBagStep(faction)
	local chain = CHAINS[faction]
	if not chain or HasBag() then
		return nil
	end
	for _, step in ipairs(chain) do
		if not Completed(step.quest) then
			if OnQuest(step.quest) then
				return step.to, true
			end
			return step.from, false
		end
	end
	return nil
end

-- The pins for one map: a list of { x, y, name, detail, action }. action is
-- "in" to hand the quest in there, "take" to take it, nil on a way pin.
function Module.SleepingBagPins(mapID, faction)
	local spot, turnIn = Module.SleepingBagStep(faction)
	if not spot then
		return nil
	end
	local list
	local sideNote = SIDE_NOTES[faction] and SIDE_NOTES[faction][spot]
	local low = (_G.UnitLevel and _G.UnitLevel("player") or START_LEVEL) < START_LEVEL
	for _, pin in ipairs(SPOTS[spot]) do
		if pin[1] == mapID then
			local detail = pin[5]
			if sideNote then
				detail = detail .. "\n" .. sideNote
			end
			if low then
				detail = detail .. "\n" .. L["The chain opens at level 14."]
			end
			list = list or {}
			list[#list + 1] = { pin[2], pin[3], pin[4], detail, not pin[6] and (turnIn and "in" or "take") or nil }
		end
	end
	return list
end
