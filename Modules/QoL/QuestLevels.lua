--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/QuestLevels.lua
	Purpose:
		Put the quest level in front of quest titles where the game leaves it
		out, and a gold star on quests that are new in Forever
		(Core/ForeverQuests.lua). That covers the quest list of a gossip window
		and of a greeting, and the title of a quest's text. The quest log, the
		tracker and the map have the level already.

		It uses the game's own format, with a + for elite quests, in the title's
		own color, as every difficulty color is too faint on parchment. All
		changes are post hooks on text the game has just set.

		The level and the star are two features that share these hooks, and the
		engine keeps a shared hook on until both are off. Titles already
		prefixed keep the prefix until the window draws them again.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local _G = _G
local format = string.format
local setmetatable = setmetatable

local C_QuestLog = C_QuestLog

-- Kept here rather than on Blizzard's buttons.
local prefixed = setmetatable({}, { __mode = "k" })

-- "[12] " or "[12+] ".
local function Level(questID, level)
	if not Module:IsFeatureRunning("QuestLevels") then
		return ""
	end
	if not level or level <= 0 then
		level = questID and C_QuestLog.GetQuestDifficultyLevel(questID)
	end
	if not level or level <= 0 then
		return ""
	end
	local elite = questID and C_QuestLog.IsEliteQuest and C_QuestLog.IsEliteQuest(questID) and "+" or ""
	return format("[%d%s] ", level, elite)
end

local function Prefix(questID, level)
	local prefix = Level(questID, level) .. K.QuestStar(questID)
	return prefix ~= "" and prefix or nil
end

-- The list is measured on a hidden button before it is drawn, and Setup fills
-- that one and the rows alike. With the prefix on both, a title that takes a
-- second line has room for it.
local function OnGossipSetup(button, info)
	if not (Module:IsFeatureRunning("QuestLevels") or Module:IsFeatureRunning("ForeverStar")) then
		return
	end
	local prefix = info and info.questID and Prefix(info.questID, info.questLevel)
	if prefix then
		button:UpdateTitleForQuest(info.questID, prefix .. info.title, info.isIgnored, info.isTrivial)
	end
end

-- The game makes its buttons at the first gossip and copies these functions onto
-- them, so a hook put on later, with the option, would miss them.
for _, mixin in pairs({ _G.GossipAvailableQuestButtonMixin, _G.GossipActiveQuestButtonMixin }) do
	hooksecurefunc(mixin, "Setup", OnGossipSetup)
end

local function OnGreetingShow()
	local panel = _G.QuestFrameGreetingPanel
	local pool = panel and panel.titleButtonPool
	if not pool then
		return
	end
	for button in pool:EnumerateActive() do
		local id = button:GetID()
		local questID
		if button.isActive == 1 then
			questID = GetActiveQuestID(id)
		else
			questID = select(5, GetAvailableQuestInfo(id))
		end
		local prefix = questID and Prefix(questID)
		local text = button:GetText()
		-- The panel can be refreshed in place, so a title already carrying the
		-- prefix is left as it is.
		if prefix and text and text ~= prefixed[button] then
			button:SetText(prefix .. text)
			prefixed[button] = button:GetText()
			-- The panel sized the row before the prefix, which can add a line.
			if button.Icon then
				button:SetHeight(math.max(button:GetTextHeight() + 2, button.Icon:GetHeight()))
			end
		end
	end
end

local function OnShowTitle()
	local header = _G.QuestInfoTitleHeader
	local frame = _G.QuestInfoFrame
	if not header or not header:IsShown() then
		return
	end
	local questID
	if frame and frame.questLog then
		questID = C_QuestLog.GetSelectedQuest()
	else
		questID = GetQuestID()
	end
	local prefix = questID and questID > 0 and Prefix(questID)
	local text = header:GetText()
	if prefix and text and text ~= prefixed[header] then
		header:SetText(prefix .. text)
		prefixed[header] = header:GetText()
	end
end

-- Shared by both features. StopFeature switches the hooks off.
function Module:SetupQuestTitles()
	-- The panel's XML OnShow holds the function itself, so the script is hooked
	-- for that path and the global for the refresh the quest frame calls by name.
	local greeting = _G.QuestFrameGreetingPanel
	if greeting then
		self:HookScript(greeting, "OnShow", OnGreetingShow)
	end
	if _G.QuestFrameGreetingPanel_OnShow then
		self:SecureHook("QuestFrameGreetingPanel_OnShow", OnGreetingShow)
	end
	-- The title is drawn from a layout table that holds QuestInfo_ShowTitle
	-- itself, so the hook goes on the call that runs the whole layout.
	if _G.QuestInfo_Display then
		self:SecureHook("QuestInfo_Display", OnShowTitle)
	end
end
