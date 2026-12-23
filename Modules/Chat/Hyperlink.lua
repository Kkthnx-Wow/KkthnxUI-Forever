--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Chat/Hyperlink.lua
	Purpose:
		Shows a tooltip when the mouse rests on a chat link (item, spell,
		achievement, quest). pcall covers link types the tooltip does not support.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Chat")

local _G = _G
local pcall = pcall

local NUM_FRAMES = Constants.ChatFrameConstants.MaxChatWindows

local function OnHyperlinkEnter(frame, link)
	-- A link inside a secret message can be secret too and cannot be matched.
	if not C.Chat.HyperlinkTooltip or K.IsSecret(link) then
		return
	end
	local kind = link:match("^(%a+):")
	-- URLs, players and channels have no useful tooltip.
	if not kind or kind == "kkurl" or kind == "player" or kind == "channel" or kind == "BNplayer" then
		return
	end
	GameTooltip:SetOwner(frame, "ANCHOR_CURSOR")
	local ok = pcall(GameTooltip.SetHyperlink, GameTooltip, link)
	if ok then
		GameTooltip:Show()
	else
		GameTooltip:Hide()
	end
end

-- Leaving a link must not close a tooltip that something else owns.
local function OnHyperlinkLeave(frame)
	if GameTooltip:IsOwned(frame) then
		GameTooltip:Hide()
	end
end

-- Safe to call twice. StyleFrame calls it too, for windows opened after login.
function Module:HookHyperlinkFrame(frame)
	if frame and not frame.__kkuiHyperlink then
		frame.__kkuiHyperlink = true
		frame:HookScript("OnHyperlinkEnter", OnHyperlinkEnter)
		frame:HookScript("OnHyperlinkLeave", OnHyperlinkLeave)
	end
end

function Module:EnableHyperlinkTooltips()
	for i = 1, NUM_FRAMES do
		self:HookHyperlinkFrame(_G["ChatFrame" .. i])
	end
end
