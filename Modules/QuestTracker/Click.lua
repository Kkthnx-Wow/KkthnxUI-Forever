--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QuestTracker/Click.lua
	Purpose:
		What a click on a quest does: open it, untrack it with Shift, or bring up
		its menu. A plain click on the icon turns the game's arrow to the quest.

		Opening the quest log and the menu from addon code can leave taint in the
		map. Blizzard's own tracker is still there, unseen, with a title button for
		the same quest, so an invisible secure button over the row under the mouse
		clicks that one. The code that runs is Blizzard's, started by the player.

		When Blizzard's list has no button for the quest (it was longer than its
		height, or that section was folded) our own code below does the same. In
		combat the game refuses both, and the click says so.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QuestTracker")

local _G = _G
local format = string.format
local ipairs = ipairs
local type = type
local select = select
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetQuestLogQuestText = GetQuestLogQuestText
local InCombatLockdown = InCombatLockdown
local IsModifiedClick = IsModifiedClick
local C_QuestLog = C_QuestLog
local C_SuperTrack = C_SuperTrack

local ICON_ROOM = 3 -- how far around an icon a click still counts as on it

local cover
local hovered

-- Blizzard's title button for a quest, or nil. Only reads.
local function BlizzardTitle(questID)
	for _, name in ipairs(Module.HIDDEN_SECTIONS) do
		local section = _G[name]
		local block = section and section.GetExistingBlock and section:GetExistingBlock(questID)
		if block and block.id == questID and block.HeaderButton then
			return block.HeaderButton
		end
	end
end

-- Hover

local function AddFacts(record)
	local muted = K.Colors.muted
	local function Add(label, value)
		GameTooltip:AddDoubleLine(label, value, muted[1], muted[2], muted[3], 1, 1, 1)
	end
	local xp = _G.GetQuestLogRewardXP(record.id)
	if not K.IsSecret(xp) and xp and xp > 0 then
		Add(L["Experience"], _G.BreakUpLargeNumbers(xp))
	end
	local money = _G.GetQuestLogRewardMoney(record.id)
	if not K.IsSecret(money) and money and money > 0 then
		Add(L["Money"], K.CoinString(money))
	end
	local yards = Module.YardsTo(record.id)
	if yards then
		Add(L["Distance"], format(L["%d yds"], yards))
	end
end

-- Added line by line. The tooltip's own call for this makes it the main content,
-- and the game's next update of that would wipe everything else.
local function AddParty(record)
	if _G.QuestUtils_GetNumPartyMembersOnQuest(record.id) == 0 then
		return
	end
	local data = _G.C_TooltipInfo.GetQuestPartyProgress(record.id, true, true)
	if not data then
		return
	end
	GameTooltip:AddLine(" ")
	GameTooltip:AddLine(_G.PARTY_QUEST_STATUS_ON)
	for _, line in ipairs(data.lines) do
		local text, color = line.leftText, line.leftColor
		if not K.IsSecret(text) and text then
			if color then
				GameTooltip:AddLine(text, color.r, color.g, color.b, true)
			else
				GameTooltip:AddLine(text, nil, nil, nil, true)
			end
		end
	end
	GameTooltip:AddLine(" ")
end

local function ShowTooltip(row)
	local record = row.record
	Module:AnchorTooltip(GameTooltip, row)
	local star = K.QuestStar(record.id)
	GameTooltip:SetText(star .. record.title, 1, 1, 1)
	if star ~= "" then
		local gold = K.Colors.gold
		GameTooltip:AddLine(L["New in WoW: Forever, not in original Classic."], gold[1], gold[2], gold[3], true)
	end
	-- A held row can outlive its quest, and the log has moved up since.
	local logIndex = C_QuestLog.GetLogIndexForQuestID(record.id)
	local summary = logIndex and select(2, GetQuestLogQuestText(logIndex))
	if type(summary) == "string" and not K.IsSecret(summary) and summary ~= "" then
		GameTooltip:AddLine(summary, nil, nil, nil, true)
	end
	if logIndex then
		AddFacts(record)
		AddParty(record)
	end
	local muted = K.Colors.muted
	GameTooltip:AddLine(L["Click to open, Shift-click to stop tracking, right-click for more."], muted[1], muted[2], muted[3], true)
	if C.QuestTracker.ShowIcons then
		GameTooltip:AddLine(L["Click its icon to point the game's arrow at it, or to clear the arrow."], muted[1], muted[2], muted[3], true)
	end
	GameTooltip:Show()
end

function Module:DropHover()
	if hovered then
		if GameTooltip:IsOwned(hovered) then
			GameTooltip:Hide()
		end
		self:LightRow(hovered, nil)
		hovered = nil
	end
	if cover:IsShown() and not InCombatLockdown() then
		cover:Hide()
	end
end

function Module:HoverRow(row)
	if hovered ~= row then
		self:DropHover()
		hovered = row
		self:LightRow(row, true)
		ShowTooltip(row)
	end
	if InCombatLockdown() then
		return
	end
	local title = BlizzardTitle(row.record.id)
	local top, height = self:RowRect(row)
	if not title or height <= 0 then
		cover:Hide()
		return
	end
	cover:SetAttribute("clickbutton", title)
	cover:ClearAllPoints()
	cover:SetPoint("TOPLEFT", self.secureHolder, "TOPLEFT", 0, -top)
	cover:SetSize(row.placedWidth, height)
	cover:Show()
end

-- Called when the list was drawn again under the mouse. The cover stays up while
-- its row is still there, or a click caught between press and release would be
-- lost.
function Module:RefreshHover()
	if hovered and hovered.record and hovered:IsMouseOver() then
		self:HoverRow(hovered)
	else
		self:DropHover()
	end
end

function Module.OnRowEnter(row)
	Module:HoverRow(row)
end

-- The cover takes the mouse from the row it lies on, which does not count as
-- leaving.
function Module.OnRowLeave(row)
	if hovered == row and not cover:IsShown() then
		Module:DropHover()
	end
end

local function OnCoverLeave()
	Module:DropHover()
end

-- Our own clicks

function Module.CanUntrack()
	return not (_G.QuestUtil and _G.QuestUtil.CanRemoveQuestWatch) or _G.QuestUtil.CanRemoveQuestWatch()
end

-- Turn the game's arrow and map to a quest, or off when they are on it.
function Module.ToggleFocus(questID)
	C_SuperTrack.SetSuperTrackedQuestID(C_SuperTrack.GetSuperTrackedQuestID() == questID and 0 or questID)
end

-- A plain left click on the icon, with a little room around it.
local function OnIcon(row, mouseButton)
	return mouseButton == "LeftButton" and row.Icon:IsShown() and not IsModifiedClick() and row.Icon:IsMouseOver(ICON_ROOM, -ICON_ROOM, -ICON_ROOM, ICON_ROOM)
end

local function OpenMenu(row, record)
	local questID = record.id
	_G.MenuUtil.CreateContextMenu(row, function(_, root)
		root:CreateTitle(record.title)
		if C_SuperTrack.GetSuperTrackedQuestID() ~= questID then
			root:CreateButton(_G.SUPER_TRACK_QUEST, function()
				C_SuperTrack.SetSuperTrackedQuestID(questID)
			end)
		else
			root:CreateButton(_G.STOP_SUPER_TRACK_QUEST, function()
				C_SuperTrack.SetSuperTrackedQuestID(0)
			end)
		end
		-- A fight can start while the menu is open.
		root:CreateButton(_G.OBJECTIVES_VIEW_IN_QUESTLOG, function()
			if K.MenuBlocked() then
				return
			end
			_G.QuestMapFrame_OpenToQuestDetails(questID)
		end)
		if Module.CanUntrack() then
			root:CreateButton(_G.OBJECTIVES_STOP_TRACKING, function()
				C_QuestLog.RemoveQuestWatch(questID)
			end)
		end
		if C_QuestLog.IsPushableQuest(questID) and _G.IsInGroup() then
			root:CreateButton(_G.SHARE_QUEST, function()
				_G.QuestUtil.ShareQuest(questID)
			end)
		end
		root:CreateButton(_G.ABANDON_QUEST_ABBREV, function()
			_G.QuestMapQuestOptions_AbandonQuest(questID)
		end)
	end)
end

function Module.OnRowClick(row, mouseButton)
	local record = row.record
	if not record then
		return
	end
	local questID = record.id
	-- A link into the chat box is no window, so it works in combat too.
	if mouseButton == "LeftButton" and _G.ChatFrameUtil.TryInsertQuestLinkForQuestID(questID) then
		return
	end
	if K.MenuBlocked() then
		return
	end
	if OnIcon(row, mouseButton) then
		Module.ToggleFocus(questID)
	elseif mouseButton == "RightButton" then
		OpenMenu(row, record)
	elseif IsModifiedClick("QUESTWATCHTOGGLE") then
		if Module.CanUntrack() then
			C_QuestLog.RemoveQuestWatch(questID)
		end
	elseif record.complete and record.auto then
		_G.ShowQuestComplete(questID)
	else
		_G.QuestMapFrame_OpenToQuestDetails(questID)
	end
end

-- A click on the icon is ours, so the button loses its target for this one click.
local function OnCoverPreClick(_, mouseButton)
	if hovered and hovered.record and not InCombatLockdown() and OnIcon(hovered, mouseButton) then
		cover:SetAttribute("clickbutton", nil)
		Module.ToggleFocus(hovered.record.id)
	end
end

local function OnCoverPostClick()
	if hovered and hovered.record and not InCombatLockdown() then
		cover:SetAttribute("clickbutton", BlizzardTitle(hovered.record.id))
	end
end

function Module:BuildClick()
	cover = CreateFrame("Button", "KKUI_QuestTrackerClick", self.secureHolder, "SecureActionButtonTemplate")
	-- Under the item buttons, which stand on the same row.
	cover:SetFrameStrata("LOW")
	cover:SetFrameLevel(100)
	cover:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	cover:SetAttribute("useOnKeyDown", false)
	cover:SetAttribute("type", "click")
	cover:SetScript("PreClick", OnCoverPreClick)
	cover:SetScript("PostClick", OnCoverPostClick)
	cover:SetScript("OnLeave", OnCoverLeave)
	cover:Hide()
end
