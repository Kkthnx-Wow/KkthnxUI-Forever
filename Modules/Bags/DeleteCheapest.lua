--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/DeleteCheapest.lua
	Purpose:
		A one-shot bag action for a full bag in the field: find the lowest value
		grey (or player-flagged) item and, after a confirm, delete it to free a slot.
		Handy when a drop cannot fit and there is no vendor nearby.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Bags")
if not Module then
	return
end

local _G = _G
local ipairs = ipairs
local select = select
local Enum = Enum
local IsSecret = K.IsSecret
local InCombatLockdown = InCombatLockdown
local GetCursorInfo = GetCursorInfo
local ClearCursor = ClearCursor
local C_Container = C_Container
local C_Item = C_Item
local C_Timer = C_Timer
local CoinString = K.CoinString
local format = string.format

local POOR = Enum.ItemQuality and Enum.ItemQuality.Poor or 0

-- Walk the bags for the cheapest sellable item that reads as junk, either grey or
-- flagged by the player. A starred item is never offered, nor a grey in an
-- equipment set. Returns the slot and its total value.
function Module:FindCheapestJunk()
	local best, bestPrice
	for _, bag in ipairs(self.BagIDs) do
		local numSlots = C_Container.GetContainerNumSlots(bag) or 0
		for slot = 1, numSlots do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.hyperlink and not info.hasNoValue then
				local itemID = not IsSecret(info.itemID) and info.itemID or nil
				local starred = itemID and C.Bags.Favorites and C.Bags.Favorites[itemID]
				local flagged = itemID and C.Bags.JunkList and C.Bags.JunkList[itemID]
				local grey = not IsSecret(info.quality) and info.quality == POOR and not K.IsUncollectedAppearance(info.hyperlink)
				if grey and C_Container.GetContainerItemEquipmentSetInfo and C_Container.GetContainerItemEquipmentSetInfo(bag, slot) then
					grey = false
				end
				if (grey or flagged) and not starred then
					local price = select(11, C_Item.GetItemInfo(info.hyperlink)) or 0
					local total = price * (info.stackCount or 1)
					if total > 0 and (not bestPrice or total < bestPrice) then
						bestPrice = total
						best = { bag = bag, slot = slot, link = info.hyperlink, count = info.stackCount }
					end
				end
			end
		end
	end
	return best, bestPrice
end

function Module:DeleteCheapestJunk()
	if InCombatLockdown() then
		return
	end
	local item, price = self:FindCheapestJunk()
	if not item then
		K.Print(L["No junk to delete."])
		return
	end
	K.Confirm(format(L["Delete %s\nworth %s?"], item.link, CoinString(price or 0)), function()
		-- Re-check combat. The dialog stays open across a pull, and the pickup and
		-- delete pair is blocked once the player is in combat.
		if InCombatLockdown() then
			return
		end
		-- The bags can change while the dialog is up (a sort, loot onto the same
		-- stack, a move), and an item already on the cursor would be swapped into
		-- the slot. Only delete when the slot still holds the stack that was named
		-- and priced, unlocked, and the cursor was empty.
		local info = C_Container.GetContainerItemInfo(item.bag, item.slot)
		if not info or info.hyperlink ~= item.link or info.stackCount ~= item.count or info.isLocked or GetCursorInfo() then
			K.Print(L["Your bags changed, nothing was deleted."])
			return
		end
		-- A spell waiting for an item target would take the pickup as its target.
		if Module.SpellWantsItem() then
			return
		end
		C_Container.PickupContainerItem(item.bag, item.slot)
		local kind, itemID = GetCursorInfo()
		if kind ~= "item" or itemID ~= info.itemID then
			ClearCursor()
			return
		end
		if _G.DeleteCursorItem then
			_G.DeleteCursorItem()
		end
		-- The delete is restricted. Should the game ever refuse it, the item must
		-- not stay on the cursor, where the next click could drop it.
		C_Timer.After(0.5, function()
			local held, heldID = GetCursorInfo()
			if held == "item" and heldID == info.itemID then
				ClearCursor()
				K.Print(L["The game blocked the delete, the item is back in your bags."])
			end
		end)
	end)
end
