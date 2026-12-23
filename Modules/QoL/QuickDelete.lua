--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/QuickDelete.lua
	Purpose:
		Fill in the word Blizzard makes you type before destroying a good item
		or a quest item, so deleting one takes a click on Yes.

		Only the text of the dialog's edit box is set, after Blizzard has shown
		it. Yes still runs Blizzard's own accept, because the delete call is
		restricted and a replaced dialog definition would run it from addon code.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local StaticPopup_FindVisible = StaticPopup_FindVisible

-- The gamepad versions of these dialogs are already a plain Yes and No.
local TYPED = {
	DELETE_GOOD_ITEM = true,
	DELETE_GOOD_QUEST_ITEM = true,
}

local function OnPopupShown(which)
	if not TYPED[which] then
		return
	end
	local dialog = StaticPopup_FindVisible(which)
	local editBox = dialog and dialog.GetEditBox and dialog:GetEditBox()
	if editBox and DELETE_ITEM_CONFIRM_STRING then
		editBox:SetText(DELETE_ITEM_CONFIRM_STRING)
		-- Blizzard focuses the box on show, and Enter in a filled box presses
		-- Yes. Without the focus an Enter meant for chat cannot destroy the
		-- item, and Escape still cancels.
		editBox:ClearFocus()
	end
end

function Module:SetupQuickDelete()
	-- A post hook, so StaticPopup_Show has already built and shown the dialog.
	self:SecureHook("StaticPopup_Show", OnPopupShown)
end
