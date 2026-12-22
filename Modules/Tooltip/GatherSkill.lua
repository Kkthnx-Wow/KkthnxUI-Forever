--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/GatherSkill.lua
	Purpose:
		On a herb or ore node's tooltip, turn the game's "Requires Herbalism" or
		"Requires Mining" line into "Requires Herbalism (150)", coloured by your
		chance to raise the skill there the way recipes are: orange, yellow,
		green, grey. When you cannot gather it yet the game's red stays.

		A world object tooltip carries no object ID, so the node is known by its
		name, the tooltip's first line. The names below are the English client's,
		so other languages keep the plain line. The needed skill for each node is
		the classic value, and every value is one of the skill tiers in the
		Forever 1.60.1.71091 Lock table. The "Requires" line itself is matched
		through the client's own LOCKED_WITH_SPELL string, so it is found in any
		language.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local C_SkillInfo = _G.C_SkillInfo
local format = string.format
local IsSecret = K.IsSecret

-- Skill line IDs.
local HERBALISM_ID, MINING_ID = 182, 186

local HERBS = {
	["Peacebloom"] = 1,
	["Silverleaf"] = 1,
	["Earthroot"] = 15,
	["Mageroyal"] = 50,
	["Briarthorn"] = 70,
	["Stranglekelp"] = 85,
	["Bruiseweed"] = 100,
	["Wild Steelbloom"] = 115,
	["Grave Moss"] = 120,
	["Kingsblood"] = 125,
	["Liferoot"] = 150,
	["Fadeleaf"] = 160,
	["Goldthorn"] = 170,
	["Khadgar's Whisker"] = 185,
	["Wintersbite"] = 195,
	["Firebloom"] = 205,
	["Purple Lotus"] = 210,
	["Arthas' Tears"] = 220,
	["Sungrass"] = 230,
	["Blindweed"] = 235,
	["Ghost Mushroom"] = 245,
	["Gromsblood"] = 250,
	["Golden Sansam"] = 260,
	["Dreamfoil"] = 270,
	["Mountain Silversage"] = 280,
	["Plaguebloom"] = 285,
	["Icecap"] = 290,
	["Bloodvine"] = 300,
	["Black Lotus"] = 300,
}

local ORES = {
	["Copper Vein"] = 1,
	["Tin Vein"] = 65,
	["Incendicite Mineral Vein"] = 65,
	["Silver Vein"] = 75,
	["Ooze Covered Silver Vein"] = 75,
	["Lesser Bloodstone Deposit"] = 75,
	["Iron Deposit"] = 125,
	["Indurium Mineral Vein"] = 150,
	["Gold Vein"] = 155,
	["Ooze Covered Gold Vein"] = 155,
	["Mithril Deposit"] = 175,
	["Ooze Covered Mithril Deposit"] = 175,
	["Truesilver Deposit"] = 230,
	["Ooze Covered Truesilver Deposit"] = 230,
	["Dark Iron Deposit"] = 230,
	["Small Thorium Vein"] = 245,
	["Ooze Covered Thorium Vein"] = 245,
	["Rich Thorium Vein"] = 275,
	["Ooze Covered Rich Thorium Vein"] = 275,
	["Hakkari Thorium Vein"] = 275,
	["Heavy Thorium Vein"] = 300, -- Mount Hyjal
	["Small Obsidian Chunk"] = 305,
	["Large Obsidian Chunk"] = 305,
}

-- The recipe difficulty colours. A gathering node stays orange for 25 points
-- past its need, then yellow to 50, green to 100, then grey.
local COLORS = {
	orange = { 1, 0.5, 0.25 },
	yellow = { 1, 1, 0 },
	green = { 0.25, 0.75, 0.25 },
	grey = { 0.5, 0.5, 0.5 },
}

local function SkillColor(skill, need)
	local over = skill - need
	if over < 25 then
		return COLORS.orange
	elseif over < 50 then
		return COLORS.yellow
	elseif over < 100 then
		return COLORS.green
	end
	return COLORS.grey
end

-- Your skill, gear bonuses included, or nil when you do not have it.
local function PlayerSkill(skillLineID)
	local info = C_SkillInfo and C_SkillInfo.GetSkillLineInfoByID and C_SkillInfo.GetSkillLineInfoByID(skillLineID)
	if not info or not info.rank or info.rank <= 0 then
		return nil
	end
	return info.rank + (info.modifier or 0)
end

function Module:SetupGatherSkill()
	if not C.Tooltip.GatherSkill then
		return
	end
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Object) then
		return
	end
	local lockedWith = _G.LOCKED_WITH_SPELL
	local withSkill = _G.ITEM_MIN_SKILL
	if not (lockedWith and withSkill) then
		return
	end
	-- The node names below are the English ones, so the English skill names stand
	-- in when the client has no text of its own for them.
	local herbalism, mining = _G.HERBALISM or "Herbalism", _G.MINING or "Mining"
	-- The line as the game writes it, for each of the two skills.
	local kinds = {
		[format(lockedWith, herbalism)] = { name = herbalism, id = HERBALISM_ID, nodes = HERBS },
		[format(lockedWith, mining)] = { name = mining, id = MINING_ID, nodes = ORES },
	}

	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, function(tt)
		if tt:IsForbidden() or tt ~= _G.GameTooltip then
			return
		end
		local prefix = tt:GetName()
		local title = _G[prefix .. "TextLeft1"]
		local nodeName = title and title:GetText()
		if IsSecret(nodeName) or not nodeName then
			return
		end
		for i = 2, tt:NumLines() do
			local line = _G[prefix .. "TextLeft" .. i]
			local text = line and line:GetText()
			local kind = not IsSecret(text) and text and kinds[text]
			if kind then
				local need = kind.nodes[nodeName]
				if need then
					line:SetText(format(withSkill, kind.name, need))
					local skill = PlayerSkill(kind.id)
					if skill and skill >= need then
						local color = SkillColor(skill, need)
						line:SetTextColor(color[1], color[2], color[3])
					end
				end
				return
			end
		end
	end)
end
