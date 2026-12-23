--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/ForeverQuests.lua
	Purpose:
		Tell a quest that is new in WoW: Forever from one original Classic had,
		and give it the gold star that stands in front of its title.

			K.IsForeverQuest(questID)   true for a new one
			K.QuestStar(questID)        the star with a space after it, or ""

		The quest tables (QuestV2) of the Classic clients from before Season of
		Discovery, 1.13.2, 1.14.0 and 1.14.4, end at quest 75300. Every quest of
		Forever above that was in none of them. About a third of those IDs are
		in today's Classic Era client as well, so "new" here means not in original
		Classic. Compared on build 1.60.1.71619.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local format = string.format
local type = type

local LAST_CLASSIC_QUEST = 75300

function K.IsForeverQuest(questID)
	if K.IsSecret(questID) or type(questID) ~= "number" then
		return false
	end
	return questID > LAST_CLASSIC_QUEST
end

-- As tall as the text (0:0), and cut a little inside its cell, which leaves
-- room around an icon that text has no use for. A brighter gold than the
-- palette's, which turns bronze this small.
local TRIM = 2
local cell = K.IconCoords.star
local STAR = format("|T%s:0:0:0:0:256:256:%d:%d:%d:%d:255:205:70|t ", C.Media.Textures.UIIcons, cell[1] * 256 + TRIM, cell[2] * 256 - TRIM, cell[3] * 256 + TRIM, cell[4] * 256 - TRIM)

function K.QuestStar(questID)
	return C.QoL.ForeverStar and K.IsForeverQuest(questID) and STAR or ""
end
