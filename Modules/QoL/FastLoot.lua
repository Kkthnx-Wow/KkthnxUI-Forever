--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/FastLoot.lua
	Purpose:
		Take everything the moment a corpse or container is ready to loot, instead
		of waiting on the game's own auto loot to work down the list.

		Only runs when the game would auto loot anyway, so the Auto Loot setting
		and its modifier key keep working the way they always have. Left alone:
		slots that are locked (a roll, or an item someone else is looting), items
		at or above the group's loot threshold under group, need before greed or
		master loot, which belong to the roll or the loot master, and items that
		will not fit in the bags. Asking for an item with no room only gets an
		"Inventory is full" back from the server for every slot.

		Our loot window holds off for a moment while this runs and only opens if
		something is left, so whatever was skipped is there to take by hand.

		A bind on pickup item asks through the game's own dialog, unless the
		option to confirm it while solo is on. In a group it always asks, so an
		item never binds to you without a word while others might want it.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local band = bit.band
local max = math.max
local select = select
local C_Container = C_Container
local C_Item = C_Item
local C_PartyInfo = C_PartyInfo
local C_Timer = C_Timer
local Enum = Enum
local ConfirmLootSlot = ConfirmLootSlot
local GetLootSlotInfo = GetLootSlotInfo
local GetLootSlotLink = GetLootSlotLink
local GetLootSlotType = GetLootSlotType
local GetLootThreshold = GetLootThreshold
local GetNumLootItems = GetNumLootItems
local GetTime = GetTime
local IsInGroup = IsInGroup
local LootSlot = LootSlot
local IsSecret = K.IsSecret

-- LOOT_READY can fire twice for one loot. The second pass would only ask for
-- slots that are already on their way.
local REPEAT_GAP = 0.3
local lastRun = 0
local toldFull = false

local SLOT_ITEM = Enum.LootSlotType and Enum.LootSlotType.Item or 1
-- Backpack, the four bags and the reagent slot. Forever puts profession bags
-- (herb, enchanting) in the reagent slot, so it counts only when it reports a
-- family the item belongs to. The keyring only takes keys and is never counted.
local LAST_BAG = Enum.BagIndex and Enum.BagIndex.ReagentBag or 5

-- Loot methods where items at or above the threshold go to a roll or to the
-- loot master, not to whoever opens the corpse.
local THRESHOLD_METHODS = {}
if Enum.LootMethod then
	THRESHOLD_METHODS[Enum.LootMethod.Group] = true
	THRESHOLD_METHODS[Enum.LootMethod.Needbeforegreed] = true
	THRESHOLD_METHODS[Enum.LootMethod.Masterlooter] = true
end

local function GroupThreshold()
	if not IsInGroup() or not (C_PartyInfo and C_PartyInfo.GetLootMethod) then
		return nil
	end
	local method = C_PartyInfo.GetLootMethod()
	if method and THRESHOLD_METHODS[method] then
		return GetLootThreshold()
	end
	return nil
end

-- Whether the bags have room. A partly filled stack of the same item counts,
-- and a special bag counts only for items of its kind. An item the client has
-- not loaded yet is let through, the server has the final word anyway.
--
-- A special bag that takes the item is looked at first. Counting a herb against
-- the last normal slot would leave the next item behind although both fit.
--
-- Nothing looted has landed yet while one corpse is gone through, so what
-- earlier slots of the pass will fill is kept here and taken off.
local freeSlots = {} -- bag -> slots still free
local openStacks = {} -- item link -> room left in partly filled stacks

-- Room left in the stacks of an item you already carry. Every bag slot is asked,
-- since a stack can be split in several, and the total alone does not show that.
local function StackRoom(link, stackSize)
	if C_Item.GetItemCount(link) == 0 then
		return 0
	end
	local itemID = C_Item.GetItemInfoInstant(link)
	local room = 0
	for bag = 0, LAST_BAG do
		for slot = 1, C_Container.GetContainerNumSlots(bag) do
			if C_Container.GetContainerItemID(bag, slot) == itemID then
				local info = C_Container.GetContainerItemInfo(bag, slot)
				if info then
					room = room + max(0, stackSize - info.stackCount)
				end
			end
		end
	end
	return room
end

-- The bag an item can go to. wantSpecial asks only the bags made for its kind,
-- otherwise only the normal ones.
local function FindBag(itemFamily, wantSpecial)
	for bag = 0, LAST_BAG do
		local free, bagFamily = C_Container.GetContainerNumFreeSlots(bag)
		free = freeSlots[bag] or free
		bagFamily = bagFamily or 0
		local fits
		if wantSpecial then
			fits = band(itemFamily, bagFamily) > 0
		else
			fits = bagFamily == 0 and bag < LAST_BAG
		end
		if fits and free and free > 0 then
			return bag, free
		end
	end
end

local function HasRoom(link, quantity)
	if IsSecret(link) or not link then
		return true
	end
	quantity = quantity or 1
	local stackSize = select(8, C_Item.GetItemInfo(link))
	if not stackSize then
		return true
	end
	local open = 0
	if stackSize > 1 then
		open = openStacks[link] or StackRoom(link, stackSize)
		if open >= quantity then
			openStacks[link] = open - quantity
			return true
		end
	end
	local itemFamily = C_Item.GetItemFamily(link) or 0
	local bag, free
	if itemFamily ~= 0 then
		bag, free = FindBag(itemFamily, true)
	end
	if not bag then
		bag, free = FindBag(itemFamily, false)
	end
	if not bag then
		return false
	end
	freeSlots[bag] = free - 1
	if stackSize > 1 then
		openStacks[link] = open + stackSize - quantity
	end
	return true
end

local function OnLootReady(_, _, autoLoot)
	if not autoLoot or not C.QoL.FastLoot then
		return
	end
	local now = GetTime()
	if now - lastRun < REPEAT_GAP then
		return
	end
	lastRun = now

	wipe(freeSlots)
	wipe(openStacks)
	local threshold = GroupThreshold()
	local leftForSpace = false
	-- Last to first, so a slot that empties never shifts the ones still to come.
	for i = GetNumLootItems(), 1, -1 do
		local _, _, quantity, _, quality, locked = GetLootSlotInfo(i)
		local isItem = GetLootSlotType(i) == SLOT_ITEM
		-- At or above the threshold the roll or the loot master decides.
		local forRoll = isItem and threshold and not IsSecret(quality) and quality and quality >= threshold
		if not locked and not forRoll then
			if isItem and not HasRoom(GetLootSlotLink(i), quantity) then
				leftForSpace = true
			else
				LootSlot(i)
			end
		end
	end
	-- Said once, then not again until a loot fits.
	if leftForSpace and not toldFull then
		K.Print(L["Your bags are full. The rest is left in the loot window."])
	end
	toldFull = leftForSpace
end

-- Bind on pickup, confirmed for you while solo. The game opens its question from
-- the same event, mostly before this runs, so it goes at once and never shows
-- for a frame. The second look catches one that opened after. Both name the slot,
-- so a question about another item stays.
local function OnBindConfirm(_, _, slot)
	if not C.QoL.ConfirmBoPSolo or IsInGroup() or not slot then
		return
	end
	ConfirmLootSlot(slot)
	_G.StaticPopup_Hide("LOOT_BIND", slot)
	C_Timer.After(0, function()
		_G.StaticPopup_Hide("LOOT_BIND", slot)
	end)
end

function Module:SetupFastLoot()
	self:RegisterEvent("LOOT_READY", OnLootReady)
end

-- Its own switch, so it also works with the normal loot speed.
function Module:SetupBoPConfirm()
	self:RegisterEvent("LOOT_BIND_CONFIRM", OnBindConfirm)
end
