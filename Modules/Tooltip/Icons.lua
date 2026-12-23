--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Icons.lua
	Purpose:
		Puts the item, toy, spell or mount icon next to the tooltip title and
		crops the default border off inline icons in the body.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local gsub = string.gsub
local strfind = string.find
local match = string.match
local select = select
local next = next
local IsSecret = K.IsSecret

local C_Item = C_Item
local C_Spell = C_Spell
local C_MountJournal = C_MountJournal

-- The tail of a |T tag: a 64x64 texture cropped to 5..59 on both axes, which cuts
-- off the default icon border.
local CROP = "0:0:64:64:5:59:5:59"

-- Only markup with no size, or a height and width, is cropped. A longer tail
-- names its own texcoords, such as one cell of a sprite sheet. Returning nil
-- keeps it.
local function CropIcon(path, tail)
	if tail == "" or match(tail, "^:%d*$") or match(tail, "^:%d*:%d*$") then
		return "|T" .. path .. ":14:14:" .. CROP .. "|t"
	end
end

function Module:AddTooltipIcon(icon)
	if not C.Tooltip.ShowIcons then
		return
	end

	local title = icon and _G[self:GetName() .. "TextLeft1"]
	local titleText = title and title:GetText()
	if not IsSecret(titleText) and titleText and not strfind(titleText, ":20:20:") then
		title:SetFormattedText("|T%s:20:20:" .. CROP .. "|t %s", icon, titleText)
	end

	for i = 2, self:NumLines() do
		local line = _G[self:GetName() .. "TextLeft" .. i]
		if not line then
			break
		end
		local text = line:GetText()
		if not IsSecret(text) and text and text ~= " " and strfind(text, "|T", 1, true) then
			local newText = gsub(text, "|T([^:|]+)([%d:]*)|t", CropIcon)
			-- An icon cropped on an earlier refresh comes out the same.
			if newText ~= text then
				line:SetText(newText)
			end
		end
	end
end

local TextureByType = {
	[Enum.TooltipDataType.Item] = function(id)
		return C_Item.GetItemIconByID(id)
	end,
	[Enum.TooltipDataType.Toy] = function(id)
		return C_Item.GetItemIconByID(id)
	end,
	[Enum.TooltipDataType.Spell] = function(id)
		return C_Spell.GetSpellTexture(id)
	end,
	[Enum.TooltipDataType.Mount] = function(id)
		if C_MountJournal and C_MountJournal.GetMountInfoByID then
			return select(3, C_MountJournal.GetMountInfoByID(id))
		end
	end,
}

function Module:SetupIcons()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
		return
	end

	local watched = {
		[_G.GameTooltip] = true,
		[_G.ItemRefTooltip] = true,
		[_G.ShoppingTooltip1] = true,
		[_G.ShoppingTooltip2] = true,
	}

	for tooltipType, getTex in next, TextureByType do
		TooltipDataProcessor.AddTooltipPostCall(tooltipType, function(tt)
			if C.Tooltip.ShowIcons and watched[tt] and not tt:IsForbidden() then
				local data = Module.ReadableData(tt:GetTooltipData())
				local id = data and data.id
				if not IsSecret(id) and id then
					Module.AddTooltipIcon(tt, getTex(id))
				end
			end
		end)
	end

	-- Aura tooltips get no title icon, only the crop. This post call covers every
	-- aura setter (see Module.ReadTooltipAura).
	if Enum.TooltipDataType.UnitAura then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.UnitAura, function(tt)
			if watched[tt] and not tt:IsForbidden() then
				Module.AddTooltipIcon(tt)
			end
		end)
	end
end
