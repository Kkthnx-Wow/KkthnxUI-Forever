--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Core.lua
	Purpose:
		Nameplates built on oUF's own nameplate driver. This file writes the
		console variables that size and space the plates, spawns them, and
		switches whole kinds of plate on and off around combat.

		The look lives in Style.lua, with the quest marker, castbar and auras in
		their own files.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Nameplates")

local oUF = K.oUF

local ipairs = ipairs
local SetCVar = SetCVar
local GetCVar = GetCVar
local tonumber = tonumber
local InCombatLockdown = InCombatLockdown
local UnitCanAttack = UnitCanAttack
local UnitIsPlayer = UnitIsPlayer
local UnitReaction = UnitReaction
local IsSecret = K.IsSecret

-- Whether a unit gets the name-only look: a friendly unit, or a neutral NPC you
-- cannot attack, such as a vendor on a yellow plate.
local function IsNameOnlyUnit(unit)
	if not C.Nameplate.FriendlyNameOnly or not unit then
		return false
	end
	local reaction = UnitReaction(unit, "player")
	if not IsSecret(reaction) and reaction and reaction >= 5 then
		return true
	end
	if not UnitIsPlayer(unit) then
		local attackable = UnitCanAttack("player", unit)
		return not IsSecret(attackable) and attackable == false
	end
	return false
end
Module.IsNameOnlyUnit = IsNameOnlyUnit

-- Whether this plate shows the unit behind token ("target", "focus" ...).
-- Compared by plate, not UnitIsUnit: on plate tokens that answer turns secret
-- where unit comparison is restricted (dungeons, PvP).
local function PlateIs(self, token)
	local get = C_NamePlate and C_NamePlate.GetNamePlateForUnit
	local plate = get and get(token)
	return plate ~= nil and self:GetParent() == plate
end
Module.PlateIs = PlateIs

-- Blizzard lays its own plate out again after some setting changes and moves the
-- click area back to its own health bar and name. This puts ours back, except on
-- a widget or object plate, where our frame has no unit attribute. In combat the
-- game allows it in the same moment as its own change, which is when this runs.
local hitAreaHooked = setmetatable({}, { __mode = "k" })

local function KeepHitArea(blizzard)
	local nameplate = blizzard:GetNamePlateFrame()
	local frame = nameplate and nameplate.unitFrame
	if not frame or blizzard.widgetsOnlyMode or not frame:GetAttribute("unit") then
		return
	end
	if nameplate:CanChangeHitTestPoints() then
		nameplate:ClearAllHitTestPoints()
		nameplate:SetAllHitTestPoints(frame)
	end
end

local function HookHitArea(frame)
	local nameplate = frame:GetParent()
	local blizzard = nameplate and nameplate.UnitFrame
	if blizzard and blizzard.UpdateHitTestArea and not hitAreaHooked[blizzard] then
		hitAreaHooked[blizzard] = true
		hooksecurefunc(blizzard, "UpdateHitTestArea", KeepHitArea)
	end
end

-- The friendly player plate switch (Blizzard's box and Shift-V). Newer clients
-- call it nameplateShowFriendlyPlayers, older ones nameplateShowFriends, and a
-- name the client does not know reads back as nil. Resolved on first use.
local friendlyPlayersCVar
local function FriendlyPlayersCVar()
	if friendlyPlayersCVar == nil then
		friendlyPlayersCVar = false
		for _, name in ipairs({ "nameplateShowFriendlyPlayers", "nameplateShowFriends" }) do
			if GetCVar(name) ~= nil then
				friendlyPlayersCVar = name
				break
			end
		end
	end
	return friendlyPlayersCVar or nil
end

-- Friendly player plates are only switched off if they were on, so Shift-V stays
-- the player's switch. The held state is saved, so a reload or disconnect
-- mid-fight still gives them back. NPC plates are set from our own option at
-- every login, so a flag for the session is enough for them.
local npcPlatesHeld = false
local function HoldFriendlyPlates()
	local db = C.Nameplate
	if not db.FriendlyCombatHide then
		return
	end
	local cvar = FriendlyPlayersCVar()
	if cvar and GetCVar(cvar) == "1" and _G.KkthnxUIDB then
		_G.KkthnxUIDB.friendlyPlatesHeld = true
		SetCVar(cvar, 0)
	end
	if db.ShowFriendlyNPCs and GetCVar("nameplateShowFriendlyNpcs") == "1" then
		npcPlatesHeld = true
		SetCVar("nameplateShowFriendlyNpcs", 0)
	end
end

local function ReleaseFriendlyPlates()
	local root = _G.KkthnxUIDB
	if root and root.friendlyPlatesHeld then
		root.friendlyPlatesHeld = nil
		local cvar = FriendlyPlayersCVar()
		if cvar then
			SetCVar(cvar, 1)
		end
	end
	-- Only plates we hid ourselves, so a change made in the game's own options
	-- holds. The combat hide may have been switched off during the fight.
	if npcPlatesHeld then
		npcPlatesHeld = false
		if C.Nameplate.ShowFriendlyNPCs then
			SetCVar("nameplateShowFriendlyNpcs", 1)
		end
	end
end

-- The soft target icon (the sword, hand or gear over what you would interact
-- with) belongs to Blizzard's own plate frame. oUF moves it onto the nameplate,
-- but with Blizzard's anchor and a frame level below ours, behind our name text.
-- Module.AnchorSoftIcon (Style.lua) places it over our frame. The game hands out
-- its plate frames separately from the nameplates, so this runs on every spawn.
local function PlaceSoftTargetIcon(frame)
	local nameplate = frame:GetParent()
	local blizzard = nameplate and nameplate.UnitFrame
	local icon = blizzard and blizzard.SoftTargetFrame
	if not icon or icon:IsForbidden() or not frame.Name then
		return
	end
	frame.KKUI_SoftIcon = icon
	-- Forget the last spot, so the icon is always placed fresh for this spawn.
	local state = Module.SoftIconState[icon]
	if not state then
		state = {}
		Module.SoftIconState[icon] = state
	end
	state.plate = nil
	state.owner = blizzard
	icon:SetFrameLevel(frame:GetFrameLevel() + 10)
	Module.AnchorSoftIcon(frame)
end

-- The Friendly NPC Names option on its own, so changing it leaves the plates the
-- player switched with the game's keys alone.
function Module:ApplyFriendlyNPCs()
	if InCombatLockdown() then
		K.DeferCombat("NameplateFriendlyNPCs", function()
			Module:ApplyFriendlyNPCs()
		end)
		return
	end
	SetCVar("nameplateShowFriendlyNpcs", C.Nameplate.ShowFriendlyNPCs and 1 or 0)
end

-- Runs at enable and on every loading screen, out of combat because some of
-- these are protected. The layout values are written each time. The switches for
-- whole kinds of plate are only written at login or reload, so one the player
-- flips with the game's own keys or options (Ctrl-V for enemies) holds through
-- zoning. Enemy Combat Only always writes, since it needs enemy plates hidden
-- out of combat.
function Module:SetupCVars(event, isInitialLogin, isReloadingUi)
	-- A login or reload in combat would otherwise wait for the next loading screen.
	if InCombatLockdown() then
		K.DeferCombat("NameplateCVars", function()
			Module:SetupCVars(event, isInitialLogin, isReloadingUi)
		end)
		return
	end
	local db = C.Nameplate
	local atLogin = event ~= "PLAYER_ENTERING_WORLD" or isInitialLogin or isReloadingUi

	if atLogin then
		SetCVar("nameplateShowAll", 1)
		SetCVar("nameplateShowSelf", 0)
		SetCVar("nameplateShowEnemyMinions", 1)
	end
	-- enemyCombatOnly is the option as it was at login, like the handlers that
	-- bring the plates back. The option asks for a reload, and hiding the plates
	-- before that would hide them in fights too.
	if self.enemyCombatOnly then
		SetCVar("nameplateShowEnemies", 0)
		_G.KkthnxUIDB.enemyPlatesHeld = true
	elseif atLogin then
		SetCVar("nameplateShowEnemies", 1)
		_G.KkthnxUIDB.enemyPlatesHeld = nil
	end
	-- Gives back friendly player plates still held from a fight.
	ReleaseFriendlyPlates()
	-- Off by default in the client, which gives friendly NPCs a widget-only plate
	-- that oUF keeps hidden, so quest givers and vendors would have no name.
	if atLogin then
		SetCVar("nameplateShowFriendlyNpcs", db.ShowFriendlyNPCs and 1 or 0)
	end
	-- Keep Blizzard's Show Only Name box in step with Friendly Name Only, so the
	-- two never disagree. Skipped where the client has no such setting.
	if GetCVar("nameplateShowOnlyNameForFriendlyPlayerUnits") ~= nil then
		SetCVar("nameplateShowOnlyNameForFriendlyPlayerUnits", db.FriendlyNameOnly and 1 or 0)
	end
	SetCVar("nameplateMinScale", 1)
	SetCVar("nameplateMaxScale", 1)
	SetCVar("nameplateSelectedScale", 1.1)
	-- A flat alpha, so the plates do not dim with distance. The others only fade
	-- while you have a target, as far as Non-Target Alpha asks (not at all by
	-- default).
	SetCVar("nameplateMinAlpha", 1)
	SetCVar("nameplateMaxAlpha", 1)
	SetCVar("nameplateSelectedAlpha", 1)
	SetCVar("nameplateNotSelectedAlpha", db.NonTargetAlpha or 1)
	SetCVar("nameplateOccludedAlphaMult", 0.4)
	-- No stacking CVar on this client (neither nameplateMotion nor
	-- nameplateStackingTypes), so the overlap values below do the spacing.
	SetCVar("nameplateMaxDistance", db.MaxDistance)
	SetCVar("nameplateOverlapH", 0.8)
	SetCVar("nameplateOverlapV", 1.1)
end

-- The clickable footprint of every plate, and the room they keep apart. The size
-- call is blocked in combat, so it waits for the fight to end.
local function ApplyPlateSize()
	local driver = Module.driver
	if not (driver and driver.SetSize) then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("NameplateSize", ApplyPlateSize)
		return
	end
	driver:SetSize(C.Nameplate.Width, C.Nameplate.Height + 24)
end

local function SetCVarIfChanged(name, value)
	if tonumber(GetCVar(name)) ~= value then
		SetCVar(name, value)
	end
end

-- Your focus color is repainted on the two plates it moves between, see
-- Module:OnFocusChanged in Style.lua.
local focusWatched = false
local function WatchFocus()
	local wanted = C.Nameplate.FocusHighlight and true or false
	if wanted == focusWatched then
		return
	end
	focusWatched = wanted
	if wanted then
		Module:RegisterEvent("PLAYER_FOCUS_CHANGED", "OnFocusChanged")
	else
		Module:UnregisterEvent("PLAYER_FOCUS_CHANGED", "OnFocusChanged")
	end
end

-- The options that belong to the whole set of plates rather than to one plate.
-- Called out of combat by Module:ApplySettings (Style.lua). Only what changed is
-- written, because a console variable can make Blizzard lay every plate out again.
function Module:ApplyDriverSettings()
	local db = C.Nameplate
	local driver = self.driver
	if driver.plateWidth ~= db.Width or driver.plateHeight ~= db.Height + 24 then
		ApplyPlateSize()
	end
	SetCVarIfChanged("nameplateNotSelectedAlpha", db.NonTargetAlpha or 1)
	SetCVarIfChanged("nameplateMaxDistance", db.MaxDistance)
	WatchFocus()
end

-- With our plates off, the switches we turned off in the game go back on, or its
-- own plates would stay hidden in fights too.
local function GiveBackPlates()
	local root = _G.KkthnxUIDB
	if not (root and (root.enemyPlatesHeld or root.friendlyPlatesHeld)) then
		return
	end
	if InCombatLockdown() then
		K.DeferCombat("NameplateGiveBack", GiveBackPlates)
		return
	end
	if root.enemyPlatesHeld then
		root.enemyPlatesHeld = nil
		SetCVar("nameplateShowEnemies", 1)
	end
	ReleaseFriendlyPlates()
end

function Module:OnEnable()
	if not C.Nameplate.Enable then
		GiveBackPlates()
		return
	end
	if not self.Style then
		return
	end

	if K.BuildNameplateColors then
		K.BuildNameplateColors()
	end
	-- The unit frames set the shared colors too, but they can be off, and after a
	-- /reload in combat they start only when it ends.
	if K.ApplyUnitColors then
		K.ApplyUnitColors()
	end

	self:RegisterEvent("GROUP_ROSTER_UPDATE", self.ForgetGroupTanks)
	self:RegisterEvent("PLAYER_ROLES_ASSIGNED", self.ForgetGroupTanks)

	oUF:RegisterStyle("KkthnxUI_NamePlate", self.Style)
	oUF:SetActiveStyle("KkthnxUI_NamePlate")

	local driver = oUF:SpawnNamePlates("KKUI_NamePlate")
	self.driver = driver
	-- Extras.lua tracks the plates on screen for the range fade and drops a
	-- reused plate's minion badge look.
	driver:SetAddedCallback(function(frame, _, unit)
		-- A later change of side must not be measured against this plate's last
		-- unit.
		frame.__reaction = K.UnitReactionIndex(unit)
		frame.__gone = nil
		PlaceSoftTargetIcon(frame)
		HookHitArea(frame)
		if Module.OnPlateAdded then
			Module.OnPlateAdded(frame)
		end
	end)
	-- The icon goes on to another plate, so a late raid marker update must not
	-- move it from here. Blizzard's frame can next serve a widget-only or object
	-- plate, which oUF never hands to us, so the icon's stock anchor goes back
	-- too.
	driver:SetRemovedCallback(function(frame)
		frame.__gone = true -- oUF keeps frame.unit, see BuildNext in Auras.lua
		if Module.OnPlateRemoved then
			Module.OnPlateRemoved(frame)
		end
		local icon = frame.KKUI_SoftIcon
		frame.KKUI_SoftIcon = nil
		local state = icon and Module.SoftIconState[icon]
		if state and state.owner and not icon:IsForbidden() then
			icon:ClearAllPoints()
			icon:SetPoint("BOTTOM", state.owner, "TOP", 0, -8)
			state.plate = nil
		end
	end)

	ApplyPlateSize()

	-- NamePlateDriverMixin:UpdateNamePlateSize sets Blizzard's own size again on a
	-- display size, UI scale or relevant console variable change, which throws the
	-- click area and the stacking bounds off.
	if _G.NamePlateDriverFrame and _G.NamePlateDriverFrame.UpdateNamePlateSize then
		hooksecurefunc(_G.NamePlateDriverFrame, "UpdateNamePlateSize", ApplyPlateSize)
	end

	self.enemyCombatOnly = C.Nameplate.EnemyCombatOnly
	self:SetupCVars()
	self:RegisterEvent("PLAYER_ENTERING_WORLD", "SetupCVars")

	-- Enemy plates only while fighting. The setting cannot change during combat,
	-- but PLAYER_REGEN_DISABLED fires just before the lockdown starts and
	-- PLAYER_REGEN_ENABLED just after it ends, so both can still write it.
	if self.enemyCombatOnly then
		self:RegisterEvent("PLAYER_REGEN_DISABLED", function()
			SetCVar("nameplateShowEnemies", 1)
		end)
		self:RegisterEvent("PLAYER_REGEN_ENABLED", function()
			SetCVar("nameplateShowEnemies", 0)
		end)
	end

	-- Friendly plates off while fighting, see HoldFriendlyPlates. Read live, so
	-- the option works without a reload.
	self:RegisterEvent("PLAYER_REGEN_DISABLED", HoldFriendlyPlates)
	self:RegisterEvent("PLAYER_REGEN_ENABLED", ReleaseFriendlyPlates)

	WatchFocus()

	if self.SetupTargetPower then
		self:SetupTargetPower()
	end
	if self.SetupExtras then
		self:SetupExtras()
	end
end
