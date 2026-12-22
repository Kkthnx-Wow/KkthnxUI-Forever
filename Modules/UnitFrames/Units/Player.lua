--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Player.lua
	Purpose:
		The player frame. Portrait on the left, health and power stacked, class
		resource above, debuffs above that, and a free floating castbar down by
		the action bars the way the original KkthnxUI had it.

		No name text here on purpose. You know who you are.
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
	-- The totem row sits above the frame, where combo points would. It goes
	-- before the auras so buffs above the frame stack on top of it. The swing bars
	-- live in Modules/Misc/SwingTimer.lua on movers of their own.
	Build.Totems(self)
	Build.Auras(self, cfg)

	-- In the centre column between the player and target frames, under the
	-- target bar. Lower it sat on the pet and stance row.
	local bottom = Module.CastColumn()
	Build.DetachedCastbar(self, "PlayerCastbar", "Player Castbar", "Player", { "BOTTOM", UIParent, "BOTTOM", 0, bottom }, "left")
end
