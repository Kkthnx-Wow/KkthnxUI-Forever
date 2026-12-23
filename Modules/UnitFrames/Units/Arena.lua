--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Arena.lua
	Purpose:
		Enemy frames for arena1 to arena5, the units the game uses for flag carriers
		in battlegrounds and for opponents in arenas. The target frame's look at a
		smaller size, with debuffs to the left and a castbar on top as on the boss
		frames.

		Spawning these makes oUF retire the game's own enemy frames.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

Module.Styles.Arena = function(self)
	local cfg = Module.Config("Arena")
	self.__kkuiKey = "Arena"

	Module.EnableInteraction(self, "arena")

	Build.Health(self, cfg.Height)
	Build.Power(self, Module.PowerHeight(cfg))
	Build.HealthText(self, 12)
	Build.PowerText(self, 10)

	if cfg.Portrait then
		Build.Portrait(self, "right", Module.TotalHeight(cfg))
		Build.PortraitLevel(self)
	end

	Build.Indicators(self, 14)
	Build.PvPIndicator(self, "right", 23)
	Build.Range(self)

	Build.Name(self, 11)

	if cfg.Debuffs then
		-- An enemy, so the target frame's debuff filter and not the group one.
		Build.GroupDebuffs(self, 4, cfg.Height - 2, nil, {
			{ key = "adebuffs", filter = Module.EnemyDebuffFilter(cfg), max = 4 },
		})
	end

	if cfg.Castbar then
		Build.TopCastbar(self, 18, "right")
	end
end
