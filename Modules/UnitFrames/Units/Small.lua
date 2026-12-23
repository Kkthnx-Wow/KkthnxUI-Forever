--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Small.lua
	Purpose:
		The companion frames: pet, target of target and focus target. One style covers
		them and looks up its config by unit token.

		The portrait goes on the same outer side as the parent frame's: left for the
		pet (under the player), right for the others (under target and focus). The
		bars start at the parent portrait's inner edge.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local BY_UNIT = {
	pet = "Pet",
	targettarget = "TargetOfTarget",
	focustarget = "FocusTarget",
}

Module.Styles.Small = function(self, unit)
	self.__kkuiKey = BY_UNIT[unit] or "Pet"
	local cfg = Module.Config(self.__kkuiKey)
	-- Text at its real size, see NewText. Without it these draw as big as the
	-- target frame's.
	self.__kkuiExactText = true

	Module.EnableInteraction(self, unit)

	Build.Health(self, cfg.Height)
	Build.Power(self, Module.PowerHeight(cfg))
	-- The pet and target of target only need to say how hurt they are.
	Build.HealthText(self, 12, unit == "targettarget" or unit == "pet")
	Build.Portrait(self, unit == "pet" and "left" or "right")
	Build.Indicators(self, 12)
	Build.Range(self)
	if unit == "pet" then
		Build.PetHappiness(self)
		if cfg.DispelHighlight then
			Build.DispelHighlight(self)
		end
	end

	-- The name goes first, so it sits directly above health. First name only, a
	-- surname does not fit at this width.
	Build.Name(self, 12, "[kkui:namecolor][kkui:firstname]|r[kkui:afkdnd]")

	if cfg.Debuffs then
		Build.GroupDebuffs(self, 3, cfg.Height)
	end
end
