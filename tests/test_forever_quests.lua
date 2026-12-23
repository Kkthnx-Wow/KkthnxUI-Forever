-- The gold star of quests original Classic did not have (Core/ForeverQuests.lua):
-- which quests get it, the tracker and its tooltip, the NPC windows, and that it
-- and the quest levels switch on and off without taking each other along.
local env = sandbox.env

local SECRET = setmetatable({}, {
	__lt = function()
		error("a secret was compared")
	end,
	__le = function()
		error("a secret was compared")
	end,
})
env.issecretvalue = function(value)
	return value == SECRET
end

env.C_QuestLog = {
	GetQuestDifficultyLevel = function()
		return 12
	end,
	IsEliteQuest = function()
		return false
	end,
	GetSelectedQuest = function()
		return 96877
	end,
}
local shownQuest = 96877
env.GetQuestID = function()
	return shownQuest
end
env.QuestFrameGreetingPanel_OnShow = function() end
env.QuestInfo_Display = function() end
env.GetActiveQuestID = function()
	return 783
end
env.GetAvailableQuestInfo = function()
	return false, 0, false, false, 91746
end
-- As Blizzard has them: a list is measured on a hidden button and drawn on
-- others, and both are filled by Setup.
local function QuestButtonMixin()
	return {
		UpdateTitleForQuest = function(self, _, words)
			self.words = words
			self.height = #words > 60 and 28 or 14
		end,
		Setup = function(self, info)
			self:UpdateTitleForQuest(info.questID, info.title, info.isIgnored, info.isTrivial)
		end,
	}
end
env.GossipAvailableQuestButtonMixin = QuestButtonMixin()
env.GossipActiveQuestButtonMixin = QuestButtonMixin()

local K, C = sandbox:loadCore()
sandbox:setupConfig({})

-- Which quests

check(K.IsForeverQuest(96877) == true, "Halikor's Hoof is new")
check(K.IsForeverQuest(75301) == true, "so is the first ID past original Classic's last")
check(K.IsForeverQuest(75300) == false, "the last one of original Classic is not")
check(K.IsForeverQuest(783) == false, "nor is A Threat Within")
-- These three are missing from the old quest tables, but original Classic had them.
for _, questID in ipairs({ 3382, 8193, 8249 }) do
	check(K.IsForeverQuest(questID) == false, "quest " .. questID .. " is an old one")
end
check(K.IsForeverQuest(nil) == false and K.IsForeverQuest("96877") == false, "no number, no star")
check(K.IsForeverQuest(SECRET) == false, "a secret ID is never compared")

check(C.QoL.ForeverStar == true, "on by default")
local star = K.QuestStar(96877)
check(star:find(C.Media.Textures.UIIcons, 1, true) == 3 and star:sub(-3) == "|t ", "the star comes from the icon sheet, with a space after it: " .. star)
local x1, x2, y1, y2 = star:match(":256:256:(%d+):(%d+):(%d+):(%d+):%d+:%d+:%d+|t $")
local cell = K.IconCoords.star
check(cell and tonumber(x1) >= cell[1] * 256 and tonumber(x2) <= cell[2] * 256 and tonumber(y1) >= cell[3] * 256 and tonumber(y2) <= cell[4] * 256, "from inside its own cell")
check(K.QuestStar(783) == "", "an old quest gets nothing")
C.QoL.ForeverStar = false
check(K.QuestStar(96877) == "", "off, nobody does")

-- NPC windows

sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/QuestLevels.lua")
local Module = sandbox:module("QoL")
Module.enabled = true
local header = sandbox:newFrame("FontString", "QuestInfoTitleHeader")
sandbox:newFrame("Frame", "QuestInfoFrame")
local panel = sandbox:newFrame("Frame", "QuestFrameGreetingPanel")

local function set(key, value)
	C.QoL[key] = value
	Module:ApplyFeature(key)
end
local function title(questID)
	shownQuest = questID
	header:SetText("Title")
	env.QuestInfo_Display()
	return header:GetText()
end
-- What a gossip button made by the game, as it is now, says and how tall it is.
local function gossip(questID, words, mixin)
	local button = {}
	for name, fn in pairs(mixin or env.GossipAvailableQuestButtonMixin) do
		button[name] = fn
	end
	button:Setup({ questID = questID, questLevel = 12, title = words or "Title" })
	return button.words, button.height
end

C.QoL.QuestLevels = false
set("ForeverStar", true)
check(title(96877) == star .. "Title", "the quest text has the star, got " .. tostring(header:GetText()))
env.QuestInfo_Display()
check(header:GetText() == star .. "Title", "drawn again in place it is not added twice")
check(title(783) == "Title", "an old quest keeps its title as it is")
check(gossip(96877) == star .. "Title" and gossip(783) == "Title", "the same in an NPC's list")
check(gossip(96877, nil, env.GossipActiveQuestButtonMixin) == star .. "Title", "and on a quest you are on")
check(select(2, gossip(783)) == 14 and select(2, gossip(96877, ("w"):rep(50))) == 28, "the game measures a row with the star in it, so a second line has its room")

-- A quest giver's greeting: one quest you are on, one on offer.
local function Button(id, active)
	local button = sandbox:newFrame("Button")
	button:SetID(id)
	button.isActive = active
	button:SetText("Title")
	button.Icon = {
		GetHeight = function()
			return 16
		end,
	}
	button.GetTextHeight = function()
		return 12
	end
	return button
end
local buttons = { Button(1, 1), Button(1, nil) }
panel.titleButtonPool = {
	EnumerateActive = function()
		local set = {}
		for _, button in ipairs(buttons) do
			set[button] = true
		end
		return pairs(set)
	end,
}
env.QuestFrameGreetingPanel_OnShow()
check(buttons[1]:GetText() == "Title" and buttons[2]:GetText() == star .. "Title", "and in a greeting")

set("QuestLevels", true)
check(title(96877) == "[12] " .. star .. "Title", "with levels on, the level comes first, got " .. tostring(header:GetText()))
check(gossip(96877) == "[12] " .. star .. "Title" and gossip(783) == "[12] Title", "in the list too")
set("ForeverStar", false)
check(title(96877) == "[12] Title" and gossip(96877) == "[12] Title", "the star off leaves the levels on")
set("ForeverStar", true)
set("QuestLevels", false)
check(title(96877) == star .. "Title" and gossip(96877) == star .. "Title", "the levels off leave the star on")
set("ForeverStar", false)
check(title(96877) == "Title" and gossip(96877) == "Title", "both off, titles are the game's")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
