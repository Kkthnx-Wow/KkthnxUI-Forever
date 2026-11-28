--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Core.lua
	Purpose:
		Nameplates built on oUF's own nameplate driver: a bordered health bar,
		threat colouring, target highlight, a small castbar, and personal
		debuffs. Kept lean and combat safe.

		The console variables are set once at login, out of combat, to size and
		space the plates. The look lives in Style.lua.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Nameplates")

local oUF = K.oUF

local SetCVar = SetCVar
local InCombatLockdown = InCombatLockdown

-- The soft target icon (the sword, hand or gear over what you would interact
-- with) belongs to Blizzard's own plate frame, which sits under ours. oUF moves
-- it onto the nameplate, but it keeps Blizzard's anchor, 8px into the top of a
-- frame that is not where our name is, and a frame level below ours, so it was
-- drawn behind our name text. It goes over our frame, above the name or beside a
-- raid marker (Module.AnchorSoftIcon in Style.lua). The game hands out its plate
-- frames separately from the nameplates, so this runs on every spawn, the same
-- as oUF's own reparent.
local function PlaceSoftTargetIcon(frame)
	local nameplate = frame:GetParent()
	local blizzard = nameplate and nameplate.UnitFrame
	local icon = blizzard and blizzard.SoftTargetFrame
	if not icon or icon:IsForbidden() or not frame.Name then
		return
	end
	frame.KKUI_SoftIcon = icon
	-- Forget the last spot, so the icon is always placed fresh for this spawn.
	icon.__kkuiPlate = nil
	icon:SetFrameLevel(frame:GetFrameLevel() + 10)
	Module.AnchorSoftIcon(frame)
end

-- Console variables that shape the plates. Kept conservative and only applied
-- when out of combat, since some of these are protected during combat.
function Module:SetupCVars()
	-- A login or reload in combat would otherwise wait for the next loading screen.
	if InCombatLockdown() then
		K.DeferCombat("NameplateCVars", function()
			Module:SetupCVars()
		end)
		return
	end
	local db = C.Nameplate

	SetCVar("nameplateShowAll", 1)
	SetCVar("nameplateShowSelf", 0)
	-- Out of combat here, so the combat only option starts with them hidden.
	SetCVar("nameplateShowEnemies", db.EnemyCombatOnly and 0 or 1)
	SetCVar("nameplateShowEnemyMinions", 1)
	-- Off by default in the client, which leaves friendly NPCs with a widgets only
	-- plate that oUF keeps hidden, so quest givers and vendors got no name at all.
	SetCVar("nameplateShowFriendlyNpcs", db.ShowFriendlyNPCs and 1 or 0)
	SetCVar("nameplateMinScale", 1)
	SetCVar("nameplateMaxScale", 1)
	SetCVar("nameplateSelectedScale", 1.1)
	-- Hold the plates at a flat alpha so they do not dim with distance. The
	-- other plates only fade while you have a target, and only as far as the
	-- Non-Target Alpha setting asks, which is not at all by default.
	SetCVar("nameplateMinAlpha", 1)
	SetCVar("nameplateMaxAlpha", 1)
	SetCVar("nameplateSelectedAlpha", 1)
	SetCVar("nameplateNotSelectedAlpha", db.NonTargetAlpha or 1)
	SetCVar("nameplateOccludedAlphaMult", 0.4)
	-- Stacking mode so plates slide apart instead of piling on top of each other.
	SetCVar("nameplateMotion", 1)
	-- The client's own stacking setting is the nameplateStackingTypes bitfield, which
	-- the Blizzard options write the same way. Only the enemy bit is ours.
	if C_CVar and C_CVar.SetCVarBitfield and Enum.NamePlateStackType and C_CVar.GetCVar("nameplateStackingTypes") then
		C_CVar.SetCVarBitfield("nameplateStackingTypes", Enum.NamePlateStackType.Enemy, true)
	end
	SetCVar("nameplateMaxDistance", db.MaxDistance)
	SetCVar("nameplateOverlapH", 0.8)
	SetCVar("nameplateOverlapV", 1.1)
	SetCVar("clampTargetNameplateToScreen", 1)
	SetCVar("ShowClassColorInNameplate", 1)
end

function Module:OnEnable()
	if not C.Nameplate.Enable then
		return
	end
	if not self.Style then
		return
	end

	if K.BuildNameplateColors then
		K.BuildNameplateColors()
	end

	oUF:RegisterStyle("KkthnxUI_NamePlate", self.Style)
	oUF:SetActiveStyle("KkthnxUI_NamePlate")

	-- Spawn the plates, then size the clickable footprint on the driver.
	local driver = oUF:SpawnNamePlates("KKUI_NamePlate")
	self.driver = driver
	driver:SetAddedCallback(PlaceSoftTargetIcon)
	-- The icon goes on to another plate, so a removed one must not move it on a
	-- late raid marker update.
	driver:SetRemovedCallback(function(frame)
		frame.KKUI_SoftIcon = nil
	end)

	local function ApplyPlateSize()
		if not (driver and driver.SetSize) then
			return
		end
		-- The size call is blocked in combat, so it waits for the fight to end.
		if InCombatLockdown() then
			K.DeferCombat("NameplateSize", ApplyPlateSize)
			return
		end
		driver:SetSize(C.Nameplate.Width, C.Nameplate.Height + 24)
	end
	ApplyPlateSize()

	-- Blizzard's own nameplate options pass sets its size straight back on a display
	-- size change, a UI scale change and a relevant console variable change
	-- (NamePlateDriverMixin:UpdateNamePlateOptions), which throws the click area
	-- and the stacking bounds off until a reload. Put ours back after each pass.
	if _G.NamePlateDriverFrame and _G.NamePlateDriverFrame.UpdateNamePlateOptions then
		hooksecurefunc(_G.NamePlateDriverFrame, "UpdateNamePlateOptions", ApplyPlateSize)
	end

	self:SetupCVars()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "SetupCVars")

	-- Enemy plates only while fighting. The setting cannot change during combat,
	-- but PLAYER_REGEN_DISABLED fires just before the lockdown starts and
	-- PLAYER_REGEN_ENABLED just after it ends, so both can still write it.
	if C.Nameplate.EnemyCombatOnly then
		self:RegisterEvent("PLAYER_REGEN_DISABLED", function()
			SetCVar("nameplateShowEnemies", 1)
		end)
		self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
			SetCVar("nameplateShowEnemies", 0)
		end)
	end

	if self.SetupTargetPower then
		self:SetupTargetPower()
	end
end
