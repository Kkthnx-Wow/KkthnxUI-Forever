--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Player.lua
	Purpose:
		The player frame. Portrait on the left, health and power stacked, class
		resource above and debuffs above that. The castbar floats free between the
		player and target frames. The name is off unless Show Name is on.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

Module.Styles.Player = function(self)
	local cfg = Module.Config("Player")
	self.__kkuiKey = "Player"

	Module.EnableInteraction(self, "player")

	Build.Health(self, cfg.Height)
	Build.Power(self, Module.PowerHeight(cfg))
	if cfg.CostPrediction ~= false then
		Build.CostPrediction(self)
	end
	Build.HealthText(self, 13)
	Build.PowerText(self, 11)

	Build.Portrait(self, "left")
	Build.PortraitLevel(self)

	if cfg.ShowName then
		Build.Name(self, 12)
	end

	if cfg.AdditionalPower then
		Build.AdditionalPower(self)
	end
	Build.PowerTick(self)

	Build.Indicators(self)
	Build.PlayerIndicators(self)
	Build.PvPIndicator(self, "left")
	if cfg.GroupStatus then
		Build.GroupStatus(self, "left")
	end
	if cfg.DispelHighlight then
		Build.DispelHighlight(self)
	end

	-- Upward stack, in the order they leave the health bar. The class resource
	-- builder does nothing for a class that has none.
	if cfg.ClassPower then
		Build.ClassPower(self)
	end
	-- Before the auras, so buffs above the frame stack on top of the totem row.
	Build.Totems(self)
	Build.Auras(self, cfg)

	-- Under the target bar, between the player and target frames. Lower it sat on
	-- the pet and stance row.
	local bottom = Module.CastColumn()
	Build.DetachedCastbar(self, "PlayerCastbar", "Player Castbar", "Player", { "BOTTOM", UIParent, "BOTTOM", 0, bottom }, "left")
end
