-- Review fixes around combat: the raid Power Bar modes, friendly NPC plates
-- coming back when the combat hide is switched off mid-fight, and the buff row
-- moving for the weapon enchants that are up when combat ends.
local env = sandbox.env

env.Enum = env.Enum or {}
env.Enum.NumericRuleFormatRounding = { Nearest = 0, Up = 1, Down = 2 }
env.Enum.CustomAuraButtonDispelTypeTextureStyle = { PreserveAsset = 0, Icon = 1 }
env.Minimap = sandbox.newFrame(sandbox, "Frame", "Minimap")

local powerType, role = 0, "NONE"
env.UnitPowerType = function()
	return powerType
end
env.UnitGroupRolesAssigned = function()
	return role
end

local cvars = {}
env.GetCVar = function(name)
	return cvars[name]
end
env.SetCVar = function(name, value)
	cvars[name] = tostring(value)
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.oUF = {
	RegisterStyle = function() end,
	SetActiveStyle = function() end,
	SpawnNamePlates = function()
		return { SetAddedCallback = function() end, SetRemovedCallback = function() end, SetSize = function() end }
	end,
}

-- ---------------------------------------------------------------------------
-- Raid Power Bar modes
-- ---------------------------------------------------------------------------

sandbox:load("Modules/UnitFrames/Core.lua")
local UF = sandbox:module("UnitFrames")
UF.EnableInteraction = function() end
UF.Build = setmetatable({
	Health = function(self)
		self.Health = sandbox.newFrame(sandbox, "StatusBar")
	end,
	Power = function(self)
		self.Power = sandbox.newFrame(sandbox, "StatusBar")
		self.Power.__owner = self
	end,
}, { __index = function()
	return function() end
end })
sandbox:load("Modules/UnitFrames/Units/Group.lua")

-- Is the power bar up for a raid member, in one mode, with this resource and role?
local function PowerShown(mode, resource, assigned)
	C.Unitframe.Raid.PowerMode = mode
	powerType, role = resource, assigned
	local frame = sandbox.newFrame(sandbox, "Button")
	UF.Styles.Raid(frame)
	local update = rawget(frame.Power, "PostUpdate")
	if update then
		update(frame.Power, "raid1")
	end
	return frame.Power:IsShown()
end

check(PowerShown("All", 1, "NONE"), "All shows a warrior's power bar")
check(PowerShown("Mana", 0, "NONE"), "Mana Only shows a mana user's bar")
check(not PowerShown("Mana", 1, "NONE"), "Mana Only hides a warrior's bar")
check(PowerShown("Healer", 0, "HEALER"), "Healers Only shows a healer's bar")
check(not PowerShown("Healer", 0, "DAMAGER"), "Healers Only hides a mage's bar")

-- ---------------------------------------------------------------------------
-- Friendly NPC plates held for a fight
-- ---------------------------------------------------------------------------

sandbox:load("Modules/Nameplates/Core.lua")
local NP = sandbox:module("Nameplates")
local handlers = {}
NP.RegisterEvent = function(_, event, fn)
	handlers[event] = fn
end
C.Nameplate.EnemyCombatOnly = false
C.Nameplate.ShowFriendlyNPCs = true
C.Nameplate.FriendlyCombatHide = true
cvars.nameplateShowFriendlyPlayers = "1"
NP.Style = function() end
NP:OnEnable()

local NPCS, PLAYERS = "nameplateShowFriendlyNpcs", "nameplateShowFriendlyPlayers"
handlers.PLAYER_REGEN_DISABLED()
check(cvars[NPCS] == "0" and cvars[PLAYERS] == "0", "a fight hides friendly plates")
handlers.PLAYER_REGEN_ENABLED()
check(cvars[NPCS] == "1" and cvars[PLAYERS] == "1", "and they come back after it")

handlers.PLAYER_REGEN_DISABLED()
C.Nameplate.FriendlyCombatHide = false
handlers.PLAYER_REGEN_ENABLED()
check(cvars[NPCS] == "1" and cvars[PLAYERS] == "1", "switching the hide off mid-fight still brings both back")

C.Nameplate.FriendlyCombatHide = true
cvars[NPCS] = "0"
handlers.PLAYER_REGEN_DISABLED()
handlers.PLAYER_REGEN_ENABLED()
check(cvars[NPCS] == "0", "NPC plates you switched off in the game's options stay off")

cvars[NPCS] = "1"
handlers.PLAYER_REGEN_DISABLED()
C.Nameplate.ShowFriendlyNPCs = false
handlers.PLAYER_REGEN_ENABLED()
check(cvars[NPCS] == "0", "turning Friendly NPC Names off mid-fight keeps them hidden")

-- ---------------------------------------------------------------------------
-- The buff row makes room for weapon enchants
-- ---------------------------------------------------------------------------

sandbox:load("Modules/Auras/Core.lua")
sandbox:load("Modules/Auras/WeaponEnchant.lua")
local Auras = sandbox:module("Auras")
local buffs = sandbox.newFrame(sandbox, "Frame")
rawset(buffs, "IsProtected", function()
	return true, true
end)
Auras.Buffs, Auras.enchantAnchor = buffs, sandbox.newFrame(sandbox, "Frame")
local step = C.Auras.BuffSize + C.Auras.Spacing
local function Shift()
	local _, _, _, x = buffs:GetPoint(1)
	return -x / step
end

Auras:MakeRoomForEnchants(1)
check(Shift() == 1, "one enchant moves the buffs by one icon")
sandbox.inCombat = true
Auras:MakeRoomForEnchants(0)
check(Shift() == 1, "a protected buff row does not move in combat")
Auras:MakeRoomForEnchants(1)
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(Shift() == 1, "an enchant that came back before combat ended keeps its room")

sandbox.inCombat = true
Auras:MakeRoomForEnchants(2)
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(Shift() == 2, "an enchant gained in combat gets its room after it")
