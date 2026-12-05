--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Cooldown/Core.lua
	Purpose:
		Cooldown countdown numbers.

		Midnight note: on 12.1 the cooldown start/duration is a secret value for
		most cooldowns (action bars especially), so an addon can no longer read it
		to draw its own countdown text - our old OmniCC-style counter simply had
		nothing to read and showed nothing. Blizzard renders its own countdown
		numbers untainted, so we turn those on, and the button skins keep their
		SetHideCountdownNumbers in step with the cvar. These are the only cooldown
		numbers that can read the secret duration on Midnight.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Cooldown")

local GetCVar = GetCVar
local SetCVar = SetCVar

-- The game's Show Numbers for Cooldowns setting. Kept per account, the same as
-- KkthnxUIDB, so one saved value covers every character.
local CVAR = "countdownForCooldowns"

function Module:OnEnable()
	local db = K.DB
	if C.Cooldown.Enable then
		-- Blizzard's own countdown numbers, the only ones that can read the
		-- (secret) cooldown duration. The setting as it was is kept, so turning
		-- the option off later puts it back.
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
