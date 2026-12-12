--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Arena.lua
	Purpose:
		Enemy frames for arena1 to arena5, the units the game uses for flag
		carriers in battlegrounds and for opponents in arenas. They take the
		target frame's look at a smaller size: name above health, health and
		power values on the bars, the portrait, level and PvP badge on the
		right. Debuffs fan out to the left and a castbar sits on top, as on the
		boss frames, since five of them stack in a column.

		Spawning these makes oUF retire the game's own enemy frames.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

Module.Styles.Arena = function(self)
	local cfg = C.Unitframe.Arena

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
		-- An enemy, so the target frame's debuff filter, not the group one.
		local onlyMine = C.Unitframe.Auras.OnlyPlayerDebuffs
		Build.GroupDebuffs(self, 4, cfg.Height - 2, nil, {
			{ key = "adebuffs", filter = onlyMine and "HARMFUL|PLAYER" or "HARMFUL", max = 4 },
		})
	end

	if cfg.Castbar then
		Build.TopCastbar(self, 18, "right")
	end
end
