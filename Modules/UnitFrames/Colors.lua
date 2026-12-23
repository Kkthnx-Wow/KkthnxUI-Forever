--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Colors.lua
	Purpose:
		Our power, reaction and class colors, applied over the oUF color tables so
		unit frames and nameplates share them. The power and reaction values live in
		the config. K.ApplyUnitColors reads them again.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local IsSecret = K.IsSecret
local UnitReaction = UnitReaction
local UnitSelectionType = UnitSelectionType

-- Selection types 0 to 3 (hostile, unfriendly, neutral, friendly) as reactions.
local SELECTION_REACTION = { [0] = 2, [1] = 3, [2] = 4, [3] = 5 }

-- The game's selection type wins over the raw reaction, as it is what Blizzard
-- colors by: a hated NPC that will not attack reads unfriendly orange, and
-- turns red once it fights you.
function K.UnitReactionIndex(unit)
	local selection = UnitSelectionType and UnitSelectionType(unit, true)
	if not IsSecret(selection) and selection then
		local index = SELECTION_REACTION[selection]
		if index then
			return index
		end
	end
	local reaction = UnitReaction(unit, "player")
	if not IsSecret(reaction) and reaction then
		return reaction
	end
end

local oUF = K.oUF
local colors = oUF and oUF.colors
if not colors then
	return
end

local pairs = pairs
local Enum = Enum

local CLASS = K.ClassColors

-- oUF looks a power up by token first, then by its numeric type.
local POWER_INDEX = {
	MANA = Enum.PowerType.Mana,
	RAGE = Enum.PowerType.Rage,
	FOCUS = Enum.PowerType.Focus,
	ENERGY = Enum.PowerType.Energy,
}

-- The options have no Hated, Honored or Revered picker, so these follow Hostile
-- and Friendly. Readers of C.Unitframe.ReactionColors use this too.
K.ReactionColorFrom = { [1] = 2, [6] = 5, [7] = 5 }

function K.ApplyUnitColors()
	local db = C.Unitframe
	if not db then
		return
	end

	if db.PowerColors then
		for token, c in pairs(db.PowerColors) do
			local color = oUF:CreateColor(c[1], c[2], c[3])
			colors.power[token] = color
			local index = POWER_INDEX[token]
			if index then
				colors.power[index] = color
			end
		end
	end

	if db.ReactionColors then
		for i, c in pairs(db.ReactionColors) do
			colors.reaction[i] = oUF:CreateColor(c[1], c[2], c[3])
		end
		for i, from in pairs(K.ReactionColorFrom) do
			colors.reaction[i] = colors.reaction[from] or colors.reaction[i]
		end

		-- The Gradient health color follows the palette and not oUF's pure primaries.
		local low, mid, high = colors.reaction[2], colors.reaction[4], colors.reaction[5]
		if low and mid and high then
			colors.health:SetCurve({ [0] = low, [0.5] = mid, [1] = high })
		end
	end

	for token, c in pairs(CLASS) do
		colors.class[token] = oUF:CreateColor(c[1], c[2], c[3])
	end

	-- Chat, the AFK screen and others read the player's own color from here.
	local mine = CLASS[K.Class]
	if mine then
		K.ClassColor = { r = mine[1], g = mine[2], b = mine[3] }
	end
end
