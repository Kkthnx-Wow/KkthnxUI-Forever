--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/Unusable.lua
	Purpose:
		Find gear you cannot use, so a bag slot can tint its icon red the way the
		stock bags do on merchants. LibUnfitKit decides: class rules first, then
		the item's own tooltip for anything the rules allow. It caches the verdicts
		and clears them after a level up or skill change, then the open bags are
		redrawn.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("Bags")

local Unfit = LibStub("LibUnfitKit-1.0")
local C_Item = C_Item
local IsSecret = K.IsSecret

local listening = false

-- Returns true when the item in this slot is gear the player cannot use.
function Module:IsUnusableGear(bag, slot, itemID)
	if IsSecret(itemID) or not itemID then
		return false
	end
	if not listening then
		listening = true
		Unfit.RegisterChange(self, function()
			self:MarkDirty()
		end)
	end
	local unusable = Unfit.IsUnusable(itemID, bag, slot)
	if unusable ~= false and C_Item.IsItemDataCachedByID and not C_Item.IsItemDataCachedByID(itemID) then
		-- The item's data has not loaded, so this is no answer yet or a guess by
		-- class. The call asks for the data, and ItemInfoArrived redraws once it is
		-- here.
		self.pendingItems[itemID] = true
		C_Item.GetItemInfo(itemID)
	end
	return unusable == true
end
