--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/SpecProfiles.lua
	Purpose:
		A profile for each talent group, assigned on the Profiles page. When
		the talent group changes, and at login, the profile of that group is
		picked and the reload it needs is offered. Nothing reloads by itself.

		Saved per character as KkthnxUIDB.specProfiles[character][group] = name.
-----------------------------------------------------------------------------]]

local K, _, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("SpecProfiles")

local format = string.format
local next = next
local pairs = pairs
local InCombatLockdown = InCombatLockdown
local GetNumSpecGroups = GetNumSpecGroups
local GetActiveSpecGroup = C_SpecializationInfo and C_SpecializationInfo.GetActiveSpecGroup

function K.NumTalentGroups()
	return GetNumSpecGroups and GetNumSpecGroups() or 1
end

function K.ActiveTalentGroup()
	return GetActiveSpecGroup and GetActiveSpecGroup() or 1
end

local function Assigned()
	local store = KkthnxUIDB.specProfiles
	return store and store[K.GetCharKey()]
end

-- Returns nil when the group has none.
function K:GetSpecProfile(group)
	local mine = Assigned()
	local name = mine and mine[group]
	return name and KkthnxUIDB.profiles[name] and name or nil
end

-- The profile Check picked and the player has not reloaded into.
local picked

-- A profile picked by hand stays the pick of the talent group it was picked in,
-- or the next login would undo it.
function K:KeepSpecProfile(name)
	picked = nil
	local group = K.ActiveTalentGroup()
	if self:GetSpecProfile(group) then
		Assigned()[group] = name
	end
end

-- Called for a deleted profile.
function K:ForgetSpecProfile(name)
	for _, groups in pairs(KkthnxUIDB.specProfiles or {}) do
		for group, assigned in pairs(groups) do
			if assigned == name then
				groups[group] = nil
			end
		end
	end
end

local CHECK_KEY = "SpecProfiles.Check"

local Check
function Check()
	if InCombatLockdown() then
		K.DeferCombat(CHECK_KEY, Check)
		return
	end
	local name = K:GetSpecProfile(K.ActiveTalentGroup())
	if not name then
		-- A switch that was asked for and declined ends with its talent group.
		if picked and picked == K:GetPendingProfileName() then
			K:SetProfile(K:GetActiveProfileName(), true)
		end
		return
	end
	if name ~= K:GetPendingProfileName() then
		K:SetProfile(name, true)
		picked = name
	end
	if name ~= K:GetActiveProfileName() then
		K.Confirm(format(L["This talent group uses the profile %s. Reload the UI now to switch?"], name), function()
			-- The window may have stood open through a fight or another change.
			if InCombatLockdown() then
				Check()
			elseif K:GetSpecProfile(K.ActiveTalentGroup()) == name then
				ReloadUI()
			end
		end)
	end
end

-- Without a name, takes the group's profile away. The current one then stays.
function K:SetSpecProfile(group, name)
	local store = KkthnxUIDB.specProfiles or {}
	KkthnxUIDB.specProfiles = store
	local key = K.GetCharKey()
	store[key] = store[key] or {}
	store[key][group] = name
	if not next(store[key]) then
		store[key] = nil
	end
	if group == K.ActiveTalentGroup() then
		Check()
	end
end

function Module:OnEnable()
	self:RegisterEvent("ACTIVE_TALENT_GROUP_CHANGED", Check)
	Check()
end
