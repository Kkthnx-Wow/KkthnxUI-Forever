--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Icons.lua
	Purpose:
		Put the item, toy, spell, or mount icon next to the tooltip title, and crop
		the default border off any inline icons in the body so they sit cleanly.

		Every line read is guarded against Midnight secrets first, then a cheap |T
		pre-filter skips lines with no texture escape before the gsub runs.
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

-- |T texcoord tail, full 64x64 texture cropped 5..59 on both axes to shave the
-- default icon border. Reused for every inline icon so they all crop the same.
local CROP = "0:0:64:64:5:59:5:59"

-- Only markup with no size, or a height and width, is cropped. A longer tail
-- already names its own texcoords, such as one cell of a sprite sheet, and
-- the 64x64 crop would show the wrong part of it. Returning nil keeps it.
local function CropIcon(path, tail)
	if tail == "" or match(tail, "^:%d*$") or match(tail, "^:%d*:%d*$") then
		return "|T" .. path .. ":14:14:" .. CROP .. "|t"
	end
end

-- Prepend the icon to the title line and crop any inline body icons.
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
			-- An icon already cropped on an earlier refresh comes out the same,
			-- so only write the line when the text changed.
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
	if not C.Tooltip.ShowIcons then
		return
	end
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
			if watched[tt] and not tt:IsForbidden() then
				local data = Module.ReadableData(tt:GetTooltipData())
				local id = data and data.id
				if not IsSecret(id) and id then
					Module.AddTooltipIcon(tt, getTex(id))
				end
			end
		end)
	end

	-- Aura tooltips get no title icon, only their inline icons cropped. The one
	-- post call covers every aura setter (see Module.ReadTooltipAura).
	if Enum.TooltipDataType.UnitAura then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.UnitAura, function(tt)
			if watched[tt] and not tt:IsForbidden() then
				Module.AddTooltipIcon(tt)
			end
		end)
	end
end
