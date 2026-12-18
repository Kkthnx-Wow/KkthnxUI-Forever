--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/MoneyFrames.lua
	Purpose:
		Our coin art wherever Blizzard draws money. This client has four ways:

		- Money buttons (MoneyFrameTemplate and its small version): merchant,
		  mail, trainer. MoneyFrame_Update sets the coins, so a hook after it puts
		  ours on the same textures.
		- Lines of text in tooltips: the sell price, flight and repair costs. They
		  carry the coins as atlas markup. Every one of them goes through
		  GameTooltip_AddColoredLine, and a hook after it rewrites the new line.
		- Money displays (MoneyDisplayFrameTemplate): auction house, crafting
		  orders, mail.
		- The boxes you type gold into: mail, trade, auction house, popups.

		The last two get their coins once, when they are made. Those that exist are
		searched for coins, and hooks catch the ones made later.

		Only the picture changes. Size, anchors and widths stay Blizzard's, so
		nothing it reads back differs, and no Blizzard function is replaced. In
		colourblind mode Blizzard shows letters, and those frames are left alone.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("MoneyFrames")

local _G = _G
local hooksecurefunc = hooksecurefunc
local ipairs = ipairs
local pairs = pairs
local type = type

local BUTTONS = {
	GoldButton = "Gold",
	SilverButton = "Silver",
	CopperButton = "Copper",
}

local ATLASES = {
	["coin-gold"] = "Gold",
	["coin-silver"] = "Silver",
	["coin-copper"] = "Copper",
}

-- Windows with money displays or gold boxes, by the addon that brings them. The
-- ones under "" are there before we are.
local WINDOWS = {
	[""] = { "TradeFrame", "StaticPopup1", "StaticPopup2", "StaticPopup3", "StaticPopup4" },
	Blizzard_MailFrame = { "MailFrame", "OpenMailFrame" },
	Blizzard_AuctionHouseUI = { "AuctionHouseFrame" },
	Blizzard_Professions = { "ProfessionsFrame" },
	Blizzard_ProfessionsCustomerOrders = { "ProfessionsCustomerOrdersFrame" },
	Blizzard_BlackMarketUI = { "BlackMarketFrame" },
}

local function SetCoinTexture(texture, coin)
	texture:SetTexture(K.CoinTextures[coin])
	-- The atlas left its crop of the shared coin sheet behind. Where the texture
	-- is taller than wide, the empty sides go instead of the coin being squeezed.
	local width, height = texture:GetSize()
	local cut = 0
	if K.IsReadable(width) and K.IsReadable(height) and width > 0 and height > width then
		cut = (1 - width / height) / 2
	end
	texture:SetTexCoord(cut, 1 - cut, 0, 1)
end

local function SetCoin(button, coin)
	local texture = button and button.GetNormalTexture and button:GetNormalTexture()
	if texture then
		SetCoinTexture(texture, coin)
	end
end

-- Runs after every MoneyFrame_Update. Setting the same file again is cheap,
-- and doing it each time covers the updates where Blizzard put its atlas back.
local function Restyle(frameOrName)
	if not C.Chat.CoinIcons then
		return
	end
	local frame = _G.GetMoneyFrame(frameOrName)
	if not frame or frame.colorblind then
		return
	end
	for key, coin in pairs(BUTTONS) do
		SetCoin(frame[key], coin)
	end
end
Module.Restyle = Restyle

-- Swaps a texture that shows one of Blizzard's coins.
local function SwapTexture(region)
	if not (C.Chat.CoinIcons and region and region.GetAtlas) then
		return
	end
	local atlas = region:GetAtlas()
	local coin = type(atlas) == "string" and not K.IsSecret(atlas) and ATLASES[atlas:lower()]
	if coin then
		SetCoinTexture(region, coin)
	end
end

local function SwapAll(frame)
	if not frame or frame:IsForbidden() then
		return
	end
	for _, region in ipairs({ frame:GetRegions() }) do
		SwapTexture(region)
	end
	for _, child in ipairs({ frame:GetChildren() }) do
		SwapAll(child)
	end
end
Module.SwapAll = SwapAll

-- After a line went into a tooltip. The line is read back rather than built
-- again, so whatever else is on it stays.
local function SwapTooltipLine(tooltip, text)
	if not C.Chat.CoinIcons or K.IsSecret(text) or type(text) ~= "string" or not text:lower():find("|a:coin-", 1, true) then
		return
	end
	if tooltip:IsForbidden() then
		return
	end
	local name = tooltip:GetName()
	local line = name and _G[name .. "TextLeft" .. tooltip:NumLines()]
	local shown = line and line:GetText()
	if type(shown) == "string" and not K.IsSecret(shown) then
		line:SetText(K.CoinMarkup(shown))
	end
end

local function HookMethod(mixin, method, texture)
	if mixin and mixin[method] then
		hooksecurefunc(mixin, method, function(self)
			SwapTexture(self[texture])
		end)
	end
end

function Module:OnEnable()
	if not C.Chat.CoinIcons or self.hooked then
		return
	end
	self.hooked = true
	if _G.MoneyFrame_Update then
		hooksecurefunc("MoneyFrame_Update", Restyle)
	end
	if _G.GameTooltip_AddColoredLine then
		hooksecurefunc("GameTooltip_AddColoredLine", SwapTooltipLine)
	end

	HookMethod(_G.MoneyDenominationDisplayMixin, "UpdateDisplayType", "Icon")
	HookMethod(_G.LargeMoneyInputBoxMixin, "OnLoad", "Icon")
	HookMethod(_G.MoneyFrameEditBoxMixin, "OnLoad", "texture")
	if _G.MoneyInputFrame_SetCompact then
		hooksecurefunc("MoneyInputFrame_SetCompact", SwapAll)
	end

	for addon, names in pairs(WINDOWS) do
		local function Search()
			for _, name in pairs(names) do
				SwapAll(_G[name])
			end
		end
		if addon == "" then
			Search()
		else
			K.OnAddOnLoaded(addon, Search)
		end
	end
	-- Splitting coins off your money. Blizzard gives copper the silver coin here.
	for coin, name in pairs({ Gold = "CoinPickupGoldIcon", Silver = "CoinPickupSilverIcon", Copper = "CoinPickupCopperIcon" }) do
		if _G[name] then
			SetCoinTexture(_G[name], coin)
		end
	end
end
