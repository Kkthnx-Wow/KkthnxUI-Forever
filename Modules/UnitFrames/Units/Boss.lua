--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Boss.lua
	Purpose:
		Boss frames, a column on the right side of the screen. The name stands above
		the health bar, debuffs fan out to the left, and each has an attached castbar.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

Module.Styles.Boss = function(self)
	local cfg = Module.Config("Boss")
	self.__kkuiKey = "Boss"

	Module.EnableInteraction(self, "boss")

	Build.Health(self, cfg.Height)
	Build.Power(self, Module.PowerHeight(cfg))

	-- On the right, clear of the debuffs that fan out to the left.
	if cfg.Portrait then
		Build.Portrait(self, "right", Module.TotalHeight(cfg))
		Build.PortraitLevel(self)
	end

	Build.Name(self, 11)
	Build.HealthText(self, 11)
	Build.PowerText(self, 9)

	Build.AlternativePower(self)
	Build.Indicators(self, 14)
	Build.Range(self)

	if cfg.Debuffs then
		-- A boss is an enemy, so the group row's dispellable and raid-flagged filters
		-- would leave it empty. It follows the target frame's filter.
		Build.GroupDebuffs(self, 4, cfg.Height - 2, nil, {
			{ key = "bdebuffs", filter = Module.EnemyDebuffFilter(cfg), max = 4 },
		})
	end

	if cfg.Castbar then
		Build.TopCastbar(self, 18, "right")
	end
end
