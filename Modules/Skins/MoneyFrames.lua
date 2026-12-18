--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/MoneyFrames.lua
	Purpose:
		Blizzard's money frames draw our coin art: the sell price in item
		tooltips, the merchant, mail and trainer money, and every other frame
		built on MoneyFrameTemplate or SmallMoneyFrameTemplate.

		Each coin is a button whose normal texture Blizzard sets with SetAtlas
		in MoneyFrame_Update, and only when the frame's icons are marked dirty.
		A hook after that update swaps the file on those same textures. Size,
		anchors and button widths stay Blizzard's, so nothing it reads back
		changes, and no Blizzard function is replaced. In colourblind mode
		Blizzard clears the textures for text symbols, and those frames are left
		as they are.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("MoneyFrames")

local _G = _G
local pairs = pairs
local hooksecurefunc = hooksecurefunc

local BUTTONS = {
	GoldButton = "Gold",
	SilverButton = "Silver",
	CopperButton = "Copper",
}

local function SetCoin(button, coin)
	local texture = button and button.GetNormalTexture and button:GetNormalTexture()
	if texture then
		texture:SetTexture(K.CoinTextures[coin])
		-- The atlas left its crop of the shared coin sheet behind.
		texture:SetTexCoord(0, 1, 0, 1)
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

function Module:OnEnable()
	if not C.Chat.CoinIcons or self.hooked or not _G.MoneyFrame_Update then
		return
	end
	self.hooked = true
	hooksecurefunc("MoneyFrame_Update", Restyle)
end
