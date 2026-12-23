--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/IDs.lua
	Purpose:
		Adds the spell, item, toy, currency, mount, aura and NPC ID at the bottom
		of a tooltip. Secret IDs are skipped.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Tooltip")

local strsplit = strsplit
local IsSecret = K.IsSecret

local ID_COLOR = { K.Colors.info[1], K.Colors.info[2], K.Colors.info[3] }

-- A post call must not Show the tooltip: Blizzard shows it right after, and a
-- Show from here runs its OnShow under our taint. Post calls cannot be removed,
-- so they are always added and read the option each time.
local function AddID(tt, label, id)
	if not C.Tooltip.ShowIDs or IsSecret(id) or not id then
		return
	end
	tt:AddDoubleLine(label, tostring(id), K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3], ID_COLOR[1], ID_COLOR[2], ID_COLOR[3])
end

function Module:SetupIDs()
	if not (TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType) then
		return
	end

	local DT = Enum.TooltipDataType

	local function onSpell(tt, data)
		data = Module.ReadableData(data)
		if not tt:IsForbidden() and data then
			AddID(tt, L["Spell ID"], data.id)
		end
	end
	if DT.Spell then
		TooltipDataProcessor.AddTooltipPostCall(DT.Spell, onSpell)
	end

	local function onItem(tt, data)
		data = Module.ReadableData(data)
		if not tt:IsForbidden() and data then
			AddID(tt, L["Item ID"], data.id)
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
			data = Module.ReadableData(data)
			if not tt:IsForbidden() and data then
				AddID(tt, L["Currency ID"], data.id)
			end
		end)
	end

	if DT.Mount then
		TooltipDataProcessor.AddTooltipPostCall(DT.Mount, function(tt, data)
			data = Module.ReadableData(data)
			if not tt:IsForbidden() and data then
				AddID(tt, L["Mount ID"], data.id)
			end
		end)
	end

	-- The NPC ID is the sixth field of a creature or vehicle GUID. A secret GUID
	-- cannot be split.
	if DT.Unit then
		TooltipDataProcessor.AddTooltipPostCall(DT.Unit, function(tt, data)
			data = Module.ReadableData(data)
			if tt:IsForbidden() or not data then
				return
			end
			local guid = data.guid
			if IsSecret(guid) or not guid then
				return
			end
			local kind, _, _, _, _, npcID = strsplit("-", guid)
			if kind == "Creature" or kind == "Vehicle" then
				AddID(tt, L["NPC ID"], npcID)
			end
		end)
	end

	-- Covers every aura setter (see Module.ReadTooltipAura).
	if DT.UnitAura then
		TooltipDataProcessor.AddTooltipPostCall(DT.UnitAura, function(tt, data)
			if not tt:IsForbidden() and C.Tooltip.ShowIDs then
				AddID(tt, L["Spell ID"], (Module.ReadTooltipAura(tt, data)))
			end
		end)
	end
end
