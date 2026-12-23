--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Core.lua
	Purpose:
		Creates the Tooltip module, sets up the other files in this folder on
		enable and holds the readers for tooltip data and auras that they share.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Tooltip")

local pcall = pcall
local IsSecret = K.IsSecret
local canaccesstable = _G.canaccesstable

-- Returns nil when the table is secret or out of reach. In combat indexing such a
-- table errors.
function Module.ReadableData(data)
	if IsSecret(data) or type(data) ~= "table" or (canaccesstable and canaccesstable(data) == false) then
		return nil
	end
	return data
end

-- Every aura setter (SetUnitAura, SetUnitBuff, SetUnitDebuff and the
-- ByAuraInstanceID forms) makes UnitAura tooltip data, so one UnitAura post call
-- covers them all. data.id is the aura's spell ID. When it is missing, the aura
-- is read again from the getter's arguments.
local AURA_FILTER = { GetUnitAura = false, GetUnitBuff = "HELPFUL", GetUnitDebuff = "HARMFUL" }

-- Returns the spell ID and the unit, each nil when unknown or secret.
function Module.ReadTooltipAura(tt, data)
	local info = tt.GetProcessingTooltipInfo and tt:GetProcessingTooltipInfo()
	local args = info and info.getterArgs
	local unit = args and args[1]
	if IsSecret(unit) then
		unit = nil
	end
	-- A secret ID is never compared, so the lookup by aura only runs when the ID
	-- is plainly missing.
	data = Module.ReadableData(data)
	local spellID = data and data.id
	local idSecret = IsSecret(spellID)
	local key = args and args[2]
	local getter = info and info.getterName
	if not idSecret and spellID == nil and unit and not IsSecret(key) and key ~= nil and type(getter) == "string" then
		local aura
		local filter = AURA_FILTER[getter]
		if filter ~= nil then
			local extra = args[3]
			if IsSecret(extra) then
				extra = nil
			end
			if filter and extra and extra ~= "" then
				filter = filter .. "|" .. extra
			end
			aura = K.GetAuraData(unit, key, filter or extra)
		elseif getter:find("ByAuraInstanceID", 1, true) and C_UnitAuras and C_UnitAuras.GetAuraDataByAuraInstanceID then
			-- Throws on a secret aura while tainted, so it needs pcall.
			local ok, result = pcall(C_UnitAuras.GetAuraDataByAuraInstanceID, unit, key)
			aura = ok and result or nil
		end
		if not IsSecret(aura) and aura then
			spellID = aura.spellId
		end
	end
	if IsSecret(spellID) then
		spellID = nil
	end
	return spellID, unit
end

-- Mount journal index for a spell, or false. Cached, since a hovered unit frame
-- rebuilds its tooltip several times a second and each rebuild asks about every
-- buff.
local mountBySpell = {}

function Module.MountFromSpell(spellID)
	local index = mountBySpell[spellID]
	if index == nil then
		index = C_MountJournal and C_MountJournal.GetMountFromSpell and C_MountJournal.GetMountFromSpell(spellID) or false
		mountBySpell[spellID] = index
	end
	return index
end

function Module:OnEnable()
	if not C.Tooltip.Enable then
		return
	end

	self:SetupSkins()
	self:StyleHealthBar()
	self:SetupAnchor()
	self:SetupUnitInfo()

	if self.SetupInspect then
		self:SetupInspect()
	end
	if self.SetupIDs then
		self:SetupIDs()
	end
	if self.SetupItemCount then
		self:SetupItemCount()
	end
	if self.SetupQuestItem then
		self:SetupQuestItem()
	end
	if self.SetupIcons then
		self:SetupIcons()
	end
	if self.SetupItemStats then
		self:SetupItemStats()
	end
	if self.SetupMountSource then
		self:SetupMountSource()
	end
	if self.SetupGatherSkill then
		self:SetupGatherSkill()
	end
	-- With the mouse on someone during a reload, the game shows its tooltip
	-- before ours is set up, and that one would stay in the game's own look and
	-- place.
	local tooltip = _G.GameTooltip
	if tooltip and tooltip:IsShown() then
		tooltip:Hide()
	end
end
