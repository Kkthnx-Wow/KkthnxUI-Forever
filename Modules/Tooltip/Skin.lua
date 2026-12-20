--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Skin.lua
	Purpose:
		Apply the KkthnxUI border and dark background to the game tooltips, keep
		Blizzard from re-adding its own backdrop, and restyle the pooled bars
		(reputation, quest, item level) Blizzard injects into them.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local ipairs = ipairs
local pairs = pairs

-- Apply our border and background to a tooltip once, hiding the stock frame.
-- Which tooltips and bars are already skinned, kept here and not as keys on the
-- Blizzard frames themselves.
local skinned = setmetatable({}, { __mode = "k" })

local function SkinTooltip(tt)
	if not tt or skinned[tt] then
		return
	end
	skinned[tt] = true

	if tt.NineSlice then
		tt.NineSlice:SetAlpha(0)
	end
	if tt.SetBackdrop then
		tt:SetBackdrop(nil)
	end

	-- The navy gradient panel, matching the bags and options window instead of a
	-- flat black fill.
	K.CreateGradientBackground(tt, 0.92, true)
	K.CreateBorder(tt, nil, nil, true)
end

local function BarTexture()
	return K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI")
end

-- Skin the pooled bars Blizzard drops into tooltips (reputation, quest, item
-- level requirements). We strip their border/divider art and give them our own
-- texture and backdrop so they match the rest of the tooltip.
local function SkinInsetStatusBar(bar)
	if not bar or skinned[bar] then
		return
	end
	skinned[bar] = true
	local fill = bar:GetStatusBarTexture()
	for _, region in ipairs({ bar:GetRegions() }) do
		if region ~= fill and region.GetObjectType and region:GetObjectType() == "Texture" then
			region:SetTexture(nil)
		end
	end
	bar:SetStatusBarTexture(BarTexture())
	K.CreateBackground(bar, K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.9)
	K.CreateBorder(bar)
end

local function SkinInsetProgressBar(progressBar)
	local bar = progressBar and progressBar.Bar
	if not bar or skinned[bar] then
		return
	end
	skinned[bar] = true
	for _, key in ipairs({ "BorderLeft", "BorderRight", "BorderMid", "LeftDivider", "RightDivider" }) do
		if bar[key] then
			bar[key]:SetTexture(nil)
		end
	end
	bar:SetStatusBarTexture(BarTexture())
	K.CreateBackground(bar, K.Colors.panel[1], K.Colors.panel[2], K.Colors.panel[3], 0.9)
	K.CreateBorder(bar)
end

local SKIN_LIST = {
	"GameTooltip",
	"ItemRefTooltip",
	"ItemRefShoppingTooltip1",
	"ItemRefShoppingTooltip2",
	"ShoppingTooltip1",
	"ShoppingTooltip2",
	"FriendsTooltip",
	"EmbeddedItemTooltip",
	"WorldMapTooltip",
	"GameTooltipTooltip",
	"NamePlateTooltip",
	"BattlePetTooltip",
	"PetBattlePrimaryUnitTooltip",
	"PetBattlePrimaryAbilityTooltip",
	"ReputationParagonTooltip",
	"QuickKeybindTooltip",
	"GameSmallHeaderTooltip",
}

-- Tooltips that only exist once another addon has come in, keyed by the addon
-- that brings them. FrameStackTooltip is the /fstack readout and lives in
-- Blizzard_DebugTools, which is LoadOnDemand, so it is simply not there at login
-- and never got picked up by the list above. What's Training builds its own
-- tooltips from GameTooltipTemplate and would otherwise keep the stock look
-- next to our skinned GameTooltip.
local LOD_TOOLTIPS = {
	Blizzard_DebugTools = { "FrameStackTooltip" },
	Blizzard_EventTrace = { "EventTraceTooltip" },
	WhatsTraining = {
		"WhatsTrainingTooltip",
		"WhatsTrainingForeverTooltip",
		"WhatsTrainingCompareTooltip",
		"WhatsTrainingTrainerTooltip",
		"WhatsTrainingTomeSpellTooltip",
		"WhatsTrainingSayaadTomeTooltip",
	},
}

local function SkinLoadOnDemand(addon)
	local names = LOD_TOOLTIPS[addon]
	if not names then
		return
	end
	for _, name in ipairs(names) do
		SkinTooltip(_G[name])
	end
end

-- Tooltips that live as fields on another frame rather than as globals.
local function SkinNestedTooltips()
	if _G.QuestScrollFrame then
		SkinTooltip(_G.QuestScrollFrame.StoryTooltip)
		SkinTooltip(_G.QuestScrollFrame.CampaignTooltip)
	end
end

-- TooltipComparisonManager:AnchorShoppingTooltips lays the compare tooltips flush
-- against the main tooltip and each other, which puts two borders on one line.
-- It joins them side by side without an offset, so that join is made again with
-- our gap. The sides come from the call itself: reading the anchors back gives
-- secret values while the main tooltip's place is secret.
local COMPARE_GAP = 6
local COMPARE_JOINS = {
	LEFT = { to = "RIGHT", x = COMPARE_GAP },
	RIGHT = { to = "LEFT", x = -COMPARE_GAP },
	TOPLEFT = { to = "TOPRIGHT", x = COMPARE_GAP },
	TOPRIGHT = { to = "TOPLEFT", x = -COMPARE_GAP },
}

local function KeepGap(tt, point, relTo, relPoint, x)
	-- An offset is someone's own choice, or our call below coming back.
	if K.IsSecret(point) or K.IsSecret(relTo) or K.IsSecret(relPoint) or K.IsSecret(x) or x ~= nil then
		return
	end
	local join = COMPARE_JOINS[point]
	if join and join.to == relPoint then
		tt:SetPoint(point, relTo, relPoint, join.x, 0)
	end
end

function Module:SetupSkins()
	for _, name in ipairs(SKIN_LIST) do
		SkinTooltip(_G[name])
	end
	SkinNestedTooltips()

	-- Catch the load-on-demand tooltips, both the ones already in and any that
	-- arrive later. SkinTooltip is idempotent, so a second pass costs nothing.
	for addon in pairs(LOD_TOOLTIPS) do
		K.OnAddOnLoaded(addon, SkinLoadOnDemand)
	end

	-- Keep Blizzard from re-adding its backdrop on the tooltips we skinned. Every
	-- tooltip built from GameTooltipTemplate runs this, including other addons'
	-- tooltips we never skinned, and hiding their art left them with no
	-- background at all, so only our own are touched.
	if _G.SharedTooltip_SetBackdropStyle then
		hooksecurefunc("SharedTooltip_SetBackdropStyle", function(tt)
			-- Widget tooltips (EmbeddedItemTooltip) can be forbidden objects that we
			-- may not touch from tainted code, so skip them.
			if not tt or (tt.IsForbidden and tt:IsForbidden()) or not skinned[tt] then
				return
			end
			if tt.NineSlice then
				tt.NineSlice:SetAlpha(0)
			end
		end)
	end

	-- Skin the pooled reputation / quest / requirement bars as they are acquired.
	if _G.GameTooltip_ShowStatusBar then
		hooksecurefunc("GameTooltip_ShowStatusBar", function(tt)
			if tt.statusBarPool then
				for bar in tt.statusBarPool:EnumerateActive() do
					SkinInsetStatusBar(bar)
				end
			end
		end)
	end
	if _G.GameTooltip_ShowProgressBar then
		hooksecurefunc("GameTooltip_ShowProgressBar", function(tt)
			if tt.progressBarPool then
				for bar in tt.progressBarPool:EnumerateActive() do
					SkinInsetProgressBar(bar)
				end
			end
		end)
	end

	-- GameTooltip is already skinned above through SKIN_LIST, and its backdrop stays
	-- suppressed by the SharedTooltip_SetBackdropStyle hook. We deliberately do not
	-- hook its OnShow, an insecure script hook runs inside the same execution that
	-- built the tooltip, so on a map POI (which then adds a widget set doing secret
	-- arithmetic) it would taint that path and error. GitHub #138 and #134.

	-- A chat link's tooltip stays until it is closed, so it has a close button. At
	-- 18 it keeps clear of the item's name, which the client moves aside for it.
	local refTip = _G.ItemRefTooltip
	local close = refTip and refTip.CloseButton
	if close then
		K.SkinCloseButton(close)
		close:SetSize(18, 18)
		close:ClearAllPoints()
		close:SetPoint("TOPRIGHT", refTip, "TOPRIGHT", -4, -4)
	end

	for _, name in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2", "ItemRefShoppingTooltip1", "ItemRefShoppingTooltip2" }) do
		local tt = _G[name]
		if tt then
			hooksecurefunc(tt, "SetPoint", KeepGap)
		end
	end
end
