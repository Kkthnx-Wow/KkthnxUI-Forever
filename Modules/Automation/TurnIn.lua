--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/TurnIn.lua
	Purpose:
		Handing quests in: continuing through the progress page and completing the
		quest. On a choice of rewards the reward mode decides: leave it, mark the
		one that sells for the most, or take that one. Quests that cost gold to
		hand in can be left to you.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Automation")

local select = select
local IsSecret = K.IsSecret
local CreateFrame = CreateFrame
local C_Item = C_Item

local GetQuestID = GetQuestID
local IsQuestCompletable = IsQuestCompletable
local CompleteQuest = CompleteQuest
local GetNumQuestChoices = GetNumQuestChoices
local GetQuestItemInfo = GetQuestItemInfo
local GetQuestReward = GetQuestReward
local GetQuestMoneyToGet = GetQuestMoneyToGet
local GetNumQuestRewards = GetNumQuestRewards
local GetQuestItemLink = GetQuestItemLink
local ItemLocation = ItemLocation
local CanDualWield = CanDualWield
local UnitLevel = UnitLevel
local Enum = Enum
local ipairs = ipairs

local COIN_ICON = "Interface\\Icons\\INV_Misc_Coin_01"
-- Filling an empty slot beats any item level gain.
local EMPTY_SLOT_GAIN = 1000

-- True when handing this quest in would take gold and that is switched off.
local function CostsGold()
	if not C.AutoQuest.SkipGoldCost then
		return false
	end
	local money = GetQuestMoneyToGet()
	return not IsSecret(money) and money and money > 0 or false
end

-- Continue past the progress page when the quest can be turned in.
function Module:OnQuestProgress()
	if not self:CanAutomate(true) then
		return
	end
	local questID = GetQuestID()
	if not self:ShouldTurnIn(questID) then
		if C.AutoQuest.TurnIn and IsQuestCompletable() then
			self:NoteRisk(questID, "turnIn")
		end
		return
	end
	if CostsGold() then
		self:LeaveToPlayer(questID)
		return
	end
	if IsQuestCompletable() and self:TryAction("progress", questID) then
		CompleteQuest()
	end
end

-- ---------------------------------------------------------------------------
-- Reward choice
-- ---------------------------------------------------------------------------

-- The reward button the quest window drew for choice number index.
local function GetChoiceButton(index)
	local rewards = _G.QuestInfoRewardsFrame
	local buttons = rewards and rewards.RewardButtons
	if buttons then
		for i = 1, #buttons do
			local button = buttons[i]
			if button.type == "choice" and button:GetID() == index and button:IsShown() then
				return button
			end
		end
	end
	return nil
end

-- One badge, moved to the picked reward. A coin for the best seller, the bags'
-- green arrow for an upgrade.
local marker
local function ShowMarker(index, isUpgrade)
	local button = GetChoiceButton(index)
	if not button then
		return
	end
	if not marker then
		marker = CreateFrame("Frame")
		marker:SetSize(18, 18)
		local ring = marker:CreateTexture(nil, "ARTWORK")
		ring:SetPoint("TOPLEFT", -1, 1)
		ring:SetPoint("BOTTOMRIGHT", 1, -1)
		local c = K.Colors.highlight
		ring:SetColorTexture(c[1], c[2], c[3], 1)
		marker.ring = ring
		local icon = marker:CreateTexture(nil, "OVERLAY")
		icon:SetAllPoints()
		marker.icon = icon
	end
	if isUpgrade then
		marker.icon:SetAtlas("bags-greenarrow")
		marker.ring:Hide()
	else
		marker.icon:SetTexture(COIN_ICON)
		marker.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
		marker.ring:Show()
	end
	marker:SetParent(button)
	marker:SetFrameLevel(button:GetFrameLevel() + 5)
	marker:ClearAllPoints()
	marker:SetPoint("TOPLEFT", button, "TOPLEFT", -3, 3)
	marker:Show()
end

local function HideMarker()
	if marker then
		marker:Hide()
		marker:SetParent(nil)
	end
end

-- The choice that sells for the most. Returns nil and the first uncached item
-- when a value is still loading, and nil when nothing has any value at all.
local function FindBestChoice(numChoices)
	local bestIndex, bestValue = nil, 0
	for index = 1, numChoices do
		local _, _, count, _, _, itemID = GetQuestItemInfo("choice", index)
		if not IsSecret(itemID) and itemID then
			local value = select(11, C_Item.GetItemInfo(itemID))
			if value == nil then
				return nil, itemID
			end
			-- The price is for one, and some rewards come as a stack.
			if not IsSecret(count) and count and count > 1 then
				value = value * count
			end
			if value > bestValue then
				bestValue = value
				bestIndex = index
			end
		end
	end
	return bestIndex
end

-- How much a reward would raise the slot it goes in, or nil when it would not.
-- With Pawn loaded its own verdict decides and the gain is just "yes". Without
-- it the item level is compared, and only against a worn piece of the same
-- armor or weapon kind, so a warrior is never steered to cloth because the
-- robe happens to be higher. A slot with nothing in it counts as a clear gain.
local MAIN_HAND_SLOT = 16
local MAIN_HAND_ONLY = { MAIN_HAND_SLOT }

local function MainHandIsTwoHanded()
	local worn = ItemLocation:CreateFromEquipmentSlot(MAIN_HAND_SLOT)
	if not C_Item.DoesItemExist(worn) then
		return false
	end
	local link = C_Item.GetItemLink(worn)
	if IsSecret(link) or not link then
		return false
	end
	local _, _, _, equipLoc = C_Item.GetItemInfoInstant(link)
	return equipLoc == "INVTYPE_2HWEAPON"
end

local function UpgradeGain(index)
	local link = GetQuestItemLink("choice", index)
	if IsSecret(link) or not link then
		return nil
	end
	local isUsable = select(5, GetQuestItemInfo("choice", index))
	if not isUsable then
		return nil
	end

	-- Pawn errors when asked before it is ready, so until then our own
	-- comparison below answers.
	local pawn = _G.PawnShouldItemLinkHaveUpgradeArrowUnbudgeted
	local ready = _G.PawnIsReady
	if pawn and ready and ready() then
		return pawn(link, true) and 1 or nil
	end

	local _, _, _, equipLoc, _, classID, subclassID = C_Item.GetItemInfoInstant(link)
	local slots = K.GearSlotsFor[equipLoc]
	if not slots or (classID ~= Enum.ItemClass.Weapon and classID ~= Enum.ItemClass.Armor) then
		return nil
	end
	local level = C_Item.GetDetailedItemLevelInfo(link)
	if IsSecret(level) or not level then
		return nil
	end

	-- With a two-hander worn the off hand is empty but not free. An off-hand
	-- piece is no upgrade then, and a one-hand weapon only competes with the
	-- main hand.
	if slots[#slots] == 17 and MainHandIsTwoHanded() then
		if equipLoc ~= "INVTYPE_WEAPON" then
			return nil
		end
		slots = MAIN_HAND_ONLY
	elseif equipLoc == "INVTYPE_WEAPON" and not CanDualWield() then
		-- An empty off hand is no free slot for a class that cannot use it.
		slots = MAIN_HAND_ONLY
	end

	-- For a ring or a one-hand weapon the weaker of the two slots is the one to beat.
	local best
	for _, slot in ipairs(slots) do
		local worn = ItemLocation:CreateFromEquipmentSlot(slot)
		if not C_Item.DoesItemExist(worn) then
			return EMPTY_SLOT_GAIN
		end
		local wornLink = C_Item.GetItemLink(worn)
		local wornClass, wornSubclass
		if not IsSecret(wornLink) and wornLink then
			wornClass, wornSubclass = select(6, C_Item.GetItemInfoInstant(wornLink))
		end
		local wornLevel = C_Item.GetCurrentItemLevel(worn)
		if wornClass and wornClass == classID and wornSubclass == subclassID and not IsSecret(wornLevel) and wornLevel and level > wornLevel then
			local gain = level - wornLevel
			if not best or gain > best then
				best = gain
			end
		end
	end
	return best
end

-- Whether any choice is gear you can wear, now or once you reach its level. Then
-- the pick is about your gear, not gold, and a best seller is only marked, never
-- taken for you. Trinkets count here too, though nothing can compare them.
local function HasWearableChoice(numChoices, trinketsOnly)
	for index = 1, numChoices do
		local isUsable = select(5, GetQuestItemInfo("choice", index))
		local link = GetQuestItemLink("choice", index)
		if not IsSecret(link) and link then
			local _, _, _, equipLoc, _, classID = C_Item.GetItemInfoInstant(link)
			local isTrinket = equipLoc == "INVTYPE_TRINKET"
			if (isTrinket or not trinketsOnly and K.GearSlotsFor[equipLoc]) and (classID == Enum.ItemClass.Weapon or classID == Enum.ItemClass.Armor) then
				local minLevel = select(5, C_Item.GetItemInfo(link))
				if isUsable or (minLevel and minLevel > UnitLevel("player")) then
					return true
				end
			end
		end
	end
	return false
end

-- The choice that raises a slot the most, or nil when none is an upgrade. The
-- second return is true when another choice is just as good, as with two pieces
-- for an empty slot, so the first one listed is never taken for that alone.
local function FindUpgradeChoice(numChoices)
	local bestIndex, bestGain, isTied = nil, 0, false
	for index = 1, numChoices do
		local gain = UpgradeGain(index)
		if gain and gain > bestGain then
			bestIndex, bestGain, isTied = index, gain, false
		elseif gain and gain == bestGain then
			isTied = true
		end
	end
	return bestIndex, isTied
end

-- Items the reward page will hand over, every fixed reward plus the one choice.
local function RewardItemCount(numChoices)
	return (GetNumQuestRewards() or 0) + (numChoices > 0 and 1 or 0)
end

-- Take the reward, unless the bags cannot hold it. With no free slot at all the
-- game would refuse, so the quest is held and the window left to you rather than
-- trying. Fewer free slots than items is still tried, since rewards can stack
-- onto what you carry, and a refusal then holds the quest just the same.
function Module:TakeReward(questID, choice, numChoices)
	if RewardItemCount(numChoices) > 0 and self.FreeBagSlots() == 0 then
		self:HoldQuest(questID, "bags")
		return
	end
	if self:TryAction("reward", questID) then
		GetQuestReward(choice)
	end
end

-- Complete the quest, dealing with a choice of rewards as the mode says.
local pendingQuestID
function Module:OnQuestComplete()
	HideMarker()
	if not self:CanAutomate(true) then
		return
	end

	local questID = GetQuestID()
	if self:ShouldTurnIn(questID) and CostsGold() then
		self:LeaveToPlayer(questID)
	end
	local turnIn = self:ShouldTurnIn(questID) and not CostsGold()
	if not turnIn and C.AutoQuest.TurnIn then
		self:NoteRisk(questID, "turnIn")
	end
	local mode = C.AutoQuest.RewardMode
	local numChoices = GetNumQuestChoices() or 0

	if numChoices <= 1 then
		if turnIn then
			-- The same value the game's own button passes.
			self:TakeReward(questID, numChoices == 1 and 1 or 0, numChoices)
		end
		return
	end

	-- A choice we will not make is yours, so the NPC's list stops picking it.
	if mode ~= "TAKE" and mode ~= "HIGHLIGHT" then
		self:LeaveToPlayer(questID)
		return
	end

	local bestIndex, waitingItem = FindBestChoice(numChoices)
	if waitingItem then
		-- Run again once, when the item arrives, and only if the same quest is
		-- still on screen by then.
		if pendingQuestID ~= questID then
			pendingQuestID = questID
			self:WaitForItemData(waitingItem, function()
				local frame = _G.QuestFrame
				if pendingQuestID == questID and frame and frame:IsShown() and GetQuestID() == questID then
					-- Clear first, so a second cold item can wait in turn.
					pendingQuestID = nil
					self:OnQuestComplete()
				end
			end)
		end
		return
	end
	pendingQuestID = nil

	-- An upgrade for what you wear beats the best seller when that is wanted.
	local isUpgrade, isTied = false, false
	if C.AutoQuest.PreferUpgrades then
		local upgrade, tied = FindUpgradeChoice(numChoices)
		if upgrade then
			bestIndex, isUpgrade, isTied = upgrade, true, tied
		end
	end

	-- Nothing sells for anything, so there is no best to pick. Leave it to you.
	if not bestIndex then
		self:LeaveToPlayer(questID)
		return
	end

	-- Gear you could wear is your call unless it is the one clear upgrade: the robe
	-- that sells for 2 copper more is not taken over the plate you would wear.
	local isClear
	if isUpgrade then
		-- A trinket is never compared, so next to one no upgrade is clear.
		isClear = not isTied and not HasWearableChoice(numChoices, true)
	else
		isClear = not HasWearableChoice(numChoices)
	end
	if mode == "TAKE" and turnIn and isClear then
		self:TakeReward(questID, bestIndex, numChoices)
	else
		ShowMarker(bestIndex, isUpgrade)
		self:LeaveToPlayer(questID)
	end
end

function Module:OnQuestFinished()
	pendingQuestID = nil
	HideMarker()
end

function Module:SetupTurnIn()
	self:RegisterEvent("QUEST_PROGRESS", "OnQuestProgress")
	self:RegisterEvent("QUEST_COMPLETE", "OnQuestComplete")
	self:RegisterEvent("QUEST_FINISHED", "OnQuestFinished")
end

-- Switched off with a reward page open: a reward still waiting for its item data
-- must not be taken, and the marker must not stay on the game's button.
function Module:StopTurnIn()
	self:OnQuestFinished()
end
