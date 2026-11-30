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
local IsSecret = K.IsSecret

local listening = false

-- Returns true when the item in this slot is gear the player cannot use.
function Module:IsUnusableGear(bag, slot, itemID)
	if not itemID or IsSecret(itemID) then
		return false
	end
	if not listening then
		listening = true
		Unfit.RegisterChange(self, function()
			self:MarkDirty()
		end)
	end
	-- nil means the item's data has not loaded, so it draws plain until the
	-- slot is drawn again.
	return Unfit.IsUnusable(itemID, bag, slot) == true
end
