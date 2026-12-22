--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/QuestExceptions.lua
	Purpose:
		Quests and NPCs that auto quest leaves to you, because one automatic click
		on them does something you cannot take back. The game's API does not say
		which quests these are, so they are listed by ID:
			fight   accepting it starts an escort, a fight or a timed event
			choice  it shuts you out of another profession or reputation path
			rep     handing it in costs a lot of standing with another faction
			mount   the reward is a mount you get to pick once
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("Automation")

local RISKY_QUESTS = {}
Module.RiskyQuests = RISKY_QUESTS

local function Add(reason, ...)
	for i = 1, select("#", ...) do
		RISKY_QUESTS[select(i, ...)] = reason
	end
end

-- stylua: ignore start
-- Eastern Kingdoms
Add("fight", 155, 219, 309, 434, 435, 452, 590, 648, 660, 665, 667, 731, 1249, 1393, 1447, 1640, 1651, 2742, 2767, 836)
Add("fight", 3367, 3982, 4121, 4322, 5944, 6403, 7622, 93585, 96204, 96811, 99144, 99435)
-- Kalimdor
Add("fight", 863, 898, 938, 945, 976, 994, 995, 1144, 1173, 1222, 1270, 1273, 1324, 1440, 1560, 2845, 2904, 3382, 3525)
Add("fight", 4245, 4261, 4491, 4770, 4901, 4904, 4966, 5203, 5321, 5713, 5821, 5943, 6132, 6482, 6523, 6544, 6641)
Add("fight", 8736, 88857, 98430, 99053, 99123)
-- Triage, a timed event for each faction
Add("fight", 6622, 6624)
-- Riverglades, with the fights of the Bloodmaster's Ring
Add("fight", 94670, 94739, 94962, 94964, 94965, 95063, 94861, 94927, 94969, 94992, 96067)

-- Armorsmith or weaponsmith
Add("choice", 5283, 5284, 5301, 5302, 82662, 85712, 85713)
-- Goblin or gnomish engineering
Add("choice", 3526, 3629, 3633, 4181, 3630, 3632, 3634, 3635, 3637, 3638, 3640, 3642)
-- Dragonscale, elemental or tribal leatherworking
Add("choice", 5141, 5143, 5144, 5145, 5146, 5148)
-- The rings of the Brood of Nozdormu, and changing from one to another
Add("choice", 8747, 8752, 8757, 8764, 8765, 8766)
-- The Totem Tote goes to the Magram or to the Gelkis
Add("choice", 93226, 93227, 94872, 94873)

-- The first quests that set the Magram and the Gelkis against each other
Add("rep", 1367, 1368, 1382, 1385)
-- Bloodsail Buccaneers, at the cost of Booty Bay
Add("rep", 1036, 4621, 9272)

-- The first mount and the epic mount of each race
Add("mount", 95511, 96982, 96989, 96994, 96996, 96997, 97017, 97045, 97046, 97171, 97446, 98166, 99326)
Add("mount", 99210, 99211, 99212, 99213, 99214, 99215, 99216, 99217, 99218, 99366, 99367)
-- stylua: ignore end

-- NPCs whose only gossip option starts a fight or moves you somewhere else.
-- Their quests are handled like any other.
Module.RiskyGossip = {
	[6109] = true, -- Azuregos
	[6497] = true, -- Astor Hadren
	[14387] = true, -- Lothos Riftwaker, into the Molten Core
	[14527] = true, -- Simone the Inconspicuous
	[14529] = true, -- Franklin the Friendly
	[14531] = true, -- Artorius the Amiable
	[14536] = true, -- Nelson the Nice
	[252800] = true, -- Aamelia Windfield
	[253847] = true, -- Elaadrin Evengale
}
