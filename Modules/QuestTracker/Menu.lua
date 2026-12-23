--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QuestTracker/Menu.lua
	Purpose:
		The menu of the tracker's header: order and filters, all zones at once, and
		what to track. The tracked quests are only changed by a click in here.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QuestTracker")

local _G = _G
local ipairs = ipairs
local C_QuestLog = C_QuestLog
local GameTooltip = GameTooltip

local ORDERS = {
	{ "LEVEL", L["Quest Level"] },
	{ "DISTANCE", L["Distance"] },
	{ "TITLE", L["Quest Title"] },
}

local function Set(key, value)
	K:SetConfig({ "QuestTracker", key }, value)
	-- The options window may be open beside it.
	if K.GUI and K.GUI.RefreshControls then
		K.GUI.RefreshControls()
	end
	Module:ApplySettings()
end

local function AddSwitch(root, label, key)
	root:CreateCheckbox(label, function()
		return C.QuestTracker[key]
	end, function()
		Set(key, not C.QuestTracker[key])
	end)
end

-- The quests the log files under the zone you are in that are not tracked yet
local function UntrackedHere()
	local found, inZone = {}, false
	for index = 1, C_QuestLog.GetNumQuestLogEntries() do
		local info = C_QuestLog.GetInfo(index)
		if info and info.isHeader then
			inZone = Module.IsCurrentZone(info.title)
		elseif info and inZone and not (info.isHidden or info.isTask or info.isBounty) and not C_QuestLog.GetQuestWatchType(info.questID) then
			found[#found + 1] = info.questID
		end
	end
	return found
end

-- Collected first, because the watch list moves up with every quest taken off it.
local function FinishedQuests()
	local found = {}
	for index = 1, C_QuestLog.GetNumQuestWatches() do
		local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(index)
		if questID and C_QuestLog.IsComplete(questID) then
			found[#found + 1] = questID
		end
	end
	return found
end

local function TrackZone()
	-- A fight can start while the menu is open.
	if K.MenuBlocked() then
		return
	end
	for _, questID in ipairs(UntrackedHere()) do
		if C_QuestLog.GetNumQuestWatches() >= Module.WatchLimit() then
			_G.UIErrorsFrame:AddMessage(_G.OBJECTIVES_WATCH_TOO_MANY, 1, 0.1, 0.1)
			return
		end
		C_QuestLog.AddQuestWatch(questID)
	end
end

local function UntrackFinished()
	if K.MenuBlocked() then
		return
	end
	for _, questID in ipairs(FinishedQuests()) do
		C_QuestLog.RemoveQuestWatch(questID)
	end
end

function Module:OpenHeaderMenu(owner)
	if not (_G.MenuUtil and _G.MenuUtil.CreateContextMenu) or K.MenuBlocked() then
		return
	end
	GameTooltip:Hide()
	_G.MenuUtil.CreateContextMenu(owner, function(_, root)
		root:CreateTitle(L["Quest Tracker"])
		local order = root:CreateButton(L["Sort Order"])
		for _, entry in ipairs(ORDERS) do
			order:CreateRadio(entry[2], function(value)
				return C.QuestTracker.SortBy == value
			end, function(value)
				Set("SortBy", value)
			end, entry[1])
		end
		AddSwitch(root, L["Ready Quests First"], "ReadyFirst")
		AddSwitch(root, L["Current Zone Only"], "ZoneOnly")
		if C.QuestTracker.GroupByZone then
			root:CreateDivider()
			root:CreateButton(L["Fold All Zones"], function()
				Module:FoldZones(true)
			end)
			root:CreateButton(L["Unfold All Zones"], function()
				Module:FoldZones(false)
			end)
		end
		root:CreateDivider()
		root:CreateButton(L["Track This Zone's Quests"], TrackZone):SetEnabled(#UntrackedHere() > 0)
		root:CreateButton(L["Stop Tracking Finished Quests"], UntrackFinished):SetEnabled(Module.CanUntrack() and #FinishedQuests() > 0)
		root:CreateDivider()
		root:CreateButton(L["Open the options"], function()
			K.GUI.OpenTo("QuestTracker")
		end)
	end)
end
