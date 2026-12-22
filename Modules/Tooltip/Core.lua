--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Tooltip/Core.lua
	Purpose:
		The Tooltip module entry point. Creates the module and, on enable, wires up
		the sibling files: skinning (Skin.lua), the health bar (HealthBar.lua), the
		movable anchor (Anchor.lua), the unit enrichments (UnitInfo.lua), the
		inspect / id add-ons (Inspect.lua, IDs.lua), the bag and bank count
		(ItemCount.lua), title icons (Icons.lua) and mount sources (MountSource.lua).
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Tooltip")

local pcall = pcall
local IsSecret = K.IsSecret
local canaccesstable = _G.canaccesstable

-- The tooltip data a post call is handed, or nil. In combat the table itself can
-- be out of reach, and indexing one then errors.
function Module.ReadableData(data)
	if IsSecret(data) or type(data) ~= "table" or (canaccesstable and canaccesstable(data) == false) then
		return nil
	end
	return data
end

-- Every aura setter (SetUnitAura, SetUnitBuff, SetUnitDebuff and their
-- ByAuraInstanceID forms, which the buff frame uses whenever a button has an
-- instance id) makes UnitAura tooltip data. So the files that read auras use
-- one UnitAura post call, not a hook per setter. data.id is the aura's spell
-- id. When it is missing, the aura is read again from the getter's arguments.
local AURA_FILTER = { GetUnitAura = false, GetUnitBuff = "HELPFUL", GetUnitDebuff = "HARMFUL" }

-- Returns the spell id and the unit of an aura tooltip, each nil when it is
-- unknown or secret.
function Module.ReadTooltipAura(tt, data)
	local info = tt.GetProcessingTooltipInfo and tt:GetProcessingTooltipInfo()
	local args = info and info.getterArgs
	local unit = args and args[1]
	if IsSecret(unit) then
		unit = nil
	end
	-- The id can be secret too, and a secret is never compared, so the lookup by
	-- aura below only runs when the id is plainly missing.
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
			-- Throws on a secret aura while tainted, so never called bare.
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

-- Mount journal index for a spell, or false. Cached for the session, since a
-- hovered unit frame rebuilds its tooltip several times a second and each
-- rebuild asks about every buff.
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
	-- With the mouse on someone during a reload, the game shows its tooltip before
	-- ours is set up, and that one stayed up in the game's own look and place.
	local tooltip = _G.GameTooltip
	if tooltip and tooltip:IsShown() then
		tooltip:Hide()
	end
end
