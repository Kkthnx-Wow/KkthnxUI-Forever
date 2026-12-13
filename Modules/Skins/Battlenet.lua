--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/Battlenet.lua
	Purpose:
		Give the Battle.net friend/broadcast toast our border and gradient. It stays
		in the game's chat alert stack, right above the social button.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Battlenet")

local _G = _G

-- Border and gradient on a toast frame, with its stock plate art blanked. The
-- social toasts inherit BackdropTemplate (BACKDROP_TOAST_12_12) rather than a
-- NineSlice, so the dark plate is a real backdrop that has to be cleared, and the
-- close button is a child we reskin to match ours.
local function SkinToast(frame)
	if not frame or frame.KKUI_Skinned then
		return
	end
	frame.KKUI_Skinned = true
	if frame.NineSlice then
		frame.NineSlice:SetAlpha(0)
	end
	if frame.Background then
		frame.Background:SetAlpha(0)
	end
	if frame.SetBackdrop then
		frame:SetBackdrop(nil)
	end
	K.CreateGradientBackground(frame, 0.9)
	K.CreateBorder(frame)

	if frame.CloseButton and K.SkinCloseButton then
		K.SkinCloseButton(frame.CloseButton)
	end
end

function Module:OnEnable()
	if not C.Chat.Enable then
		return
	end

	-- The toast keeps the game's own place in the chat alert stack, right above
	-- the social button. The chat module moves that stack's base, so the toast
	-- follows the chat without being anchored here.
	local toast = _G.BNToastFrame
	SkinToast(toast)
	-- The stack butts each alert against the one below with no space, which put
	-- the toast's border right on the social button's. So once the stack has been
	-- laid out, the toast is lifted one UI gap, and anything stacked above it
	-- follows. This is a hook after the layout, not an OnAlertAnchorUpdated
	-- function on the toast, because the game would call that from inside its own
	-- layout pass and run the rest of the pass as addon code. Its icon (BORDER
	-- layer) is left alone, the toast needs it.
	local alerts = _G.ChatAlertFrame
	if toast and alerts and alerts.UpdateAnchors then
		hooksecurefunc(alerts, "UpdateAnchors", function()
			if not toast:IsShown() then
				return
			end
			local point, relativeTo, relativePoint = toast:GetPoint(1)
			if point then
				toast:ClearAllPoints()
				toast:SetPoint(point, relativeTo, relativePoint, 0, 6)
			end
		end)
	end

	-- The GM ticket and time-alert toasts share the same plate, and so do the
	-- shard transfer countdown and the small button beside it that hides and
	-- shows it. Its close button was already parented away by the game.
	SkinToast(_G.TimeAlertFrame)

	-- The shard (world refresh) toast and its minimize button. The game places
	-- them once, off screen with our chat, so they are pinned here instead.
	local shard = _G.ShardTransferImminentFrame
	local shardButton = _G.ShardTransferImminentMinimizeButton
	local chat = _G.KKUI_ChatHolder
	SkinToast(shard)
	-- The minimize button folds the toast away and back, so it gets our fold
	-- button, a minus while the toast shows and a plus once it is folded.
	if shard and shardButton and K.SkinFoldButton then
		local setOpen = K.SkinFoldButton(shardButton)
		setOpen(shard:IsShown())
		shard:HookScript("OnShow", function()
			setOpen(true)
		end)
		shard:HookScript("OnHide", function()
			setOpen(false)
		end)
	end
	-- Above the chat alert stack: the social button and whatever is showing on
	-- it. The stack re-lays out on every alert, so the toast is re-pinned then.
	local social = _G.QuickJoinToastButton
	if shard and shardButton and social then
		local gap = 6
		local offsetX = shardButton:GetWidth() + gap
		local function PinShard()
			local top, topY = social, social:GetTop()
			for _, system in ipairs(alerts and alerts.alertFrameSubSystems or {}) do
				local frame = system.anchorFrame
				local y = frame and frame ~= social and frame:IsShown() and frame:GetTop()
				if y and (not topY or y > topY) then
					top, topY = frame, y
				end
			end
			local socialLeft, topLeft = social:GetLeft(), top:GetLeft()
			shard:ClearAllPoints()
			if socialLeft and topLeft then
				shard:SetPoint("BOTTOMLEFT", top, "TOPLEFT", socialLeft - topLeft + offsetX, gap)
			else
				shard:SetPoint("BOTTOMLEFT", social, "TOPLEFT", offsetX, gap)
			end
		end
		PinShard()
		shardButton:ClearAllPoints()
		shardButton:SetPoint("TOPRIGHT", shard, "TOPLEFT", -gap, 0)
		if alerts and alerts.UpdateAnchors then
			hooksecurefunc(alerts, "UpdateAnchors", PinShard)
		end
	elseif shard and shardButton and chat then
		local gap = 6
		shard:ClearAllPoints()
		shard:SetPoint("BOTTOMLEFT", chat, "TOPLEFT", shardButton:GetWidth() + gap, 26 + 22 + gap)
		shardButton:ClearAllPoints()
		shardButton:SetPoint("TOPRIGHT", shard, "TOPLEFT", -gap, 0)
	end
end
