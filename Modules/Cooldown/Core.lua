--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Cooldown/Core.lua
	Purpose:
		Cooldown countdown numbers.

		The start and duration of most cooldowns are secret values, so an addon cannot
		draw its own countdown. Blizzard's numbers can read them, so this turns those
		on, and the button skins keep SetHideCountdownNumbers in step with the CVar.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Cooldown")

local GetCVar = GetCVar
local SetCVar = SetCVar
local InCombatLockdown = InCombatLockdown

-- The game's Show Numbers for Cooldowns setting. The game keeps it per account,
-- the same as KkthnxUIDB, so one saved value covers every character.
local CVAR = "countdownForCooldowns"

-- The action buttons watch the CVar and redraw their numbers inside the SetCVar
-- call, so a change made in combat waits for the fight to end.
function Module:Apply()
	if InCombatLockdown() then
		K.DeferCombat("Cooldown.Apply", function()
			Module:Apply()
		end)
		return
	end
	local db = K.DB
	if C.Cooldown.Enable then
		-- The setting as it was is kept, so turning the option off puts it back.
		if GetCVar(CVAR) ~= "1" then
			if db and db.cooldownNumbersRestore == nil then
				db.cooldownNumbersRestore = GetCVar(CVAR)
			end
			SetCVar(CVAR, 1)
		end
		return
	end

	-- Only undo our own write. A value changed since then is the player's.
	local restore = db and db.cooldownNumbersRestore
	if restore ~= nil then
		db.cooldownNumbersRestore = nil
		if GetCVar(CVAR) == "1" then
			SetCVar(CVAR, restore)
		end
	end
end

function Module:OnEnable()
	self:Apply()
end
