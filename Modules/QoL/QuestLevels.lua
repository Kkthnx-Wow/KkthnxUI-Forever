--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/QuestLevels.lua
	Purpose:
		Put the quest level in front of quest titles where the game leaves it out.
		Forever already writes "[12] Title" in the quest log, the objective
		tracker and the map tooltips. The NPC windows do not, so this adds the
		same prefix to:
			the quest list in a gossip window
			the quest list in a quest giver's greeting
			the title at the top of a quest's text

		It uses the game's own format, with a + for elite quests. The number takes
		the title's own colour. These windows are parchment, where every
		difficulty colour is too faint to read. Every change is a post hook on
		text the game has just set, so nothing it does or reads is altered.

		Switches on and off without a reload. Titles already prefixed keep the
		prefix until the window draws them again.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local _G = _G
local format = string.format
local setmetatable = setmetatable

local C_QuestLog = C_QuestLog

-- Each title's prefixed text, kept here rather than on Blizzard's buttons.
local prefixed = setmetatable({}, { __mode = "k" })

-- "[12] " or "[12+] ".
local function Prefix(questID, level)
	if not level or level <= 0 then
		level = questID and C_QuestLog.GetQuestDifficultyLevel(questID)
	end
	if not level or level <= 0 then
		return nil
	end
	local elite = questID and C_QuestLog.IsEliteQuest and C_QuestLog.IsEliteQuest(questID) and "+" or ""
	return format("[%d%s] ", level, elite)
end

-- ---------------------------------------------------------------------------
-- Gossip
-- ---------------------------------------------------------------------------

local function OnGossipButton(_, button, elementData)
	-- The callback cannot be taken off, so it checks the feature instead.
	if not Module:IsFeatureRunning("QuestLevels") then
		return
	end
	local info = elementData and elementData.info
	if not info or not info.questID or not (elementData.availableQuestButton or elementData.activeQuestButton) then
		return
	end
	if not button.UpdateTitleForQuest then
		return
	end
	local prefix = Prefix(info.questID, info.questLevel)
	if prefix then
		button:UpdateTitleForQuest(info.questID, prefix .. info.title, info.isIgnored, info.isTrivial)
	end
end

local gossipHooked = false

local function HookGossip()
	if gossipHooked then
		return
	end
	local gossip = _G.GossipFrame
	local scrollBox = gossip and gossip.GreetingPanel and gossip.GreetingPanel.ScrollBox
	if not scrollBox or not scrollBox.RegisterCallback or not ScrollBoxListMixin then
		return
	end
	gossipHooked = true
	scrollBox:RegisterCallback(ScrollBoxListMixin.Event.OnInitializedFrame, OnGossipButton, Module)
end

-- ---------------------------------------------------------------------------
-- Quest greeting
-- ---------------------------------------------------------------------------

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

-- ---------------------------------------------------------------------------
-- Quest text title
-- ---------------------------------------------------------------------------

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

-- Live feature: StopFeature switches the hooks off.
function Module:SetupQuestLevels()
	HookGossip()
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
