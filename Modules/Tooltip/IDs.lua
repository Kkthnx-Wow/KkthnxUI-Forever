--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/IDs.lua
	Purpose:
		Append the spell, item, currency, mount, aura, and NPC id to the bottom of a
		tooltip. Uses the modern TooltipDataProcessor post calls plus a SetUnitAura
		hook for auras, so it stays flavor safe. Ids that arrive as secret values in
		Midnight are skipped rather than shown.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local strsplit = strsplit
local IsSecret = K.IsSecret

local ID_COLOR = { K.Colors.info[1], K.Colors.info[2], K.Colors.info[3] }

-- Append "<label>: <id>" once. AddDoubleLine puts the id on the right, coloured.
-- A post call must not Show the tooltip: Blizzard shows it right after the post
-- calls, and showing it from here runs its OnShow under our taint first. Only
-- the aura hook, which runs after Blizzard's Show, resizes it with resize.
local function AddID(tt, label, id, resize)
	if not id or IsSecret(id) then
		return
	end
	tt:AddDoubleLine(label, tostring(id), K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], ID_COLOR[1], ID_COLOR[2], ID_COLOR[3])
	if resize then
		tt:Show()
	end
end

function Module:SetupIDs()
	if not C.Tooltip.ShowIDs then
		return
	end
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
		return
	end

	local DT = Enum.TooltipDataType

	local function onSpell(tt, data)
		if not tt:IsForbidden() and data and data.id then
			AddID(tt, "Spell ID", data.id)
		end
	end
	if DT.Spell then
		TooltipDataProcessor.AddTooltipPostCall(DT.Spell, onSpell)
	end

	local function onItem(tt, data)
		if not tt:IsForbidden() and data and data.id then
			AddID(tt, "Item ID", data.id)
		end
	end
	if DT.Item then
		TooltipDataProcessor.AddTooltipPostCall(DT.Item, onItem)
	end
	if DT.Toy then
		TooltipDataProcessor.AddTooltipPostCall(DT.Toy, onItem)
	end

	if DT.Currency then
		TooltipDataProcessor.AddTooltipPostCall(DT.Currency, function(tt, data)
			if not tt:IsForbidden() and data and data.id then
				AddID(tt, "Currency ID", data.id)
			end
		end)
	end

	if DT.Mount then
		TooltipDataProcessor.AddTooltipPostCall(DT.Mount, function(tt, data)
			if not tt:IsForbidden() and data and data.id then
				AddID(tt, "Mount ID", data.id)
			end
		end)
	end

	-- NPC id, the sixth field of a creature GUID. Players and objects without that
	-- shape are skipped, and a secret GUID cannot be split so it is skipped too.
	if DT.Unit then
		TooltipDataProcessor.AddTooltipPostCall(DT.Unit, function(tt, data)
			if tt:IsForbidden() or not data then
				return
			end
			local guid = data.guid
			if not guid or IsSecret(guid) then
				return
			end
			local kind, _, _, _, _, npcID = strsplit("-", guid)
			if kind == "Creature" or kind == "Vehicle" then
				AddID(tt, "NPC ID", npcID)
			end
		end)
	end

	-- Aura spell id, read from the structured aura data behind the tooltip.
	if C_UnitAuras and C_UnitAuras.GetAuraDataByIndex then
		hooksecurefunc(_G.GameTooltip, "SetUnitAura", function(tt, unit, index, filter)
			if tt:IsForbidden() then
				return
			end
			local aura = K.GetAuraData(unit, index, filter)
			if aura and aura.spellId then
				AddID(tt, "Spell ID", aura.spellId, true)
			end
		end)
	end
end
