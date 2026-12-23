--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/MountSource.lua
	Purpose:
		Hold Shift over another player's mount buff to see whether you have the
		mount and where it comes from. The spell ID comes from the tooltip's aura
		data, never from the visible text.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Tooltip")

local _G = _G
local select = select
local IsSecret = K.IsSecret

local C_MountJournal = C_MountJournal
local IsShiftKeyDown = IsShiftKeyDown
local UnitIsPlayer = UnitIsPlayer
local UnitIsUnit = UnitIsUnit

local COLLECTED = COLLECTED
local NOT_COLLECTED = NOT_COLLECTED
local SOURCE = SOURCE

-- spell ID -> { source, index }, or false for a spell that is no mount.
local mountCache = {}

local function MountInfoBySpell(spell)
	if mountCache[spell] == nil then
		mountCache[spell] = false
		local index = Module.MountFromSpell(spell)
		if index then
			local _, mSpell = C_MountJournal.GetMountInfoByID(index)
			if spell == mSpell then
				local _, _, source = C_MountJournal.GetMountInfoExtraByID(index)
				mountCache[spell] = { source = source, index = index }
			end
		end
	end
	return mountCache[spell] or nil
end

local function IsCollected(info)
	-- The 11th return is isCollected.
	return select(11, C_MountJournal.GetMountInfoByID(info.index)) and true or false
end

-- Keeps the source block from being added twice. The secret test comes first,
-- since string functions throw on a secret line.
local function HasLine(tt, text)
	for i = 1, tt:NumLines() do
		local line = _G[tt:GetName() .. "TextLeft" .. i]
		local str = line and line:GetText()
		if not IsSecret(str) and str and str == text then
			return true
		end
	end
	return false
end

local function AddSourceLines(tt, info)
	if HasLine(tt, SOURCE) then
		return
	end
	tt:AddLine(" ")
	tt:AddDoubleLine(SOURCE, IsCollected(info) and COLLECTED or NOT_COLLECTED)
	if info.source then
		tt:AddLine(info.source, 1, 1, 1)
	end
end

local function HandleAura(tt, unit, spellID)
	if not C.Tooltip.ShowMountSource then
		return
	end
	if IsSecret(spellID) or not spellID then
		return
	end
	if not IsShiftKeyDown() or not unit then
		return
	end
	-- UnitIsUnit is secret while unit comparison is restricted. That counts as
	-- someone else, so the line is still offered.
	local isSelf = UnitIsUnit(unit, "player")
	if not UnitIsPlayer(unit) or (not IsSecret(isSelf) and isSelf) then
		return
	end

	local info = MountInfoBySpell(spellID)
	if info then
		AddSourceLines(tt, info)
	end
end

function Module:SetupMountSource()
	if self.mountSourceHooked then
		return
	end
	if not (C_MountJournal and TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType and Enum.TooltipDataType.UnitAura) then
		return
	end
	self.mountSourceHooked = true

	-- One post call for every aura setter (see Module.ReadTooltipAura). It runs
	-- before Blizzard shows and sizes the tooltip, so it must not call Show
	-- itself.
	TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.UnitAura, function(tt, data)
		if tt ~= _G.GameTooltip or tt:IsForbidden() then
			return
		end
		local spellID, unit = Module.ReadTooltipAura(tt, data)
		HandleAura(tt, unit, spellID)
	end)
end
