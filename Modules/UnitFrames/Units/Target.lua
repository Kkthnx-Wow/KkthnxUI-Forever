--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Target.lua
	Purpose:
		Target and focus. Both are the player frame mirrored: portrait on the
		right, name above health, debuffs above the name, buffs below, and a
		detached castbar.

		Focus is the same shape at a smaller size, so the two share one builder.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local function BuildMirrored(self, cfg, nameSize, style)
	Module.EnableInteraction(self, style)

	Build.Health(self, cfg.Height)
	Build.Power(self, Module.PowerHeight(cfg))
	Build.HealthText(self, nameSize + 1)
	Build.PowerText(self, 11)

	Build.Portrait(self, "right")
	Build.PortraitLevel(self)

	Build.Indicators(self)
	Build.QuestIndicator(self)
	if style == "target" then
		Build.PvPIndicator(self, "right")
		if C.Unitframe.QuestieTargetIcon then
			Build.QuestieIcon(self)
		end
	end
	Build.Range(self)

	-- Your threat on the target, on the free left end of the health bar.
	if style == "target" and C.Unitframe.Target.Threat then
		local threat = Module.NewText(self.Health, 11)
		threat:SetPoint("LEFT", self.Health, "LEFT", 3, 0)
		threat:SetJustifyH("LEFT")
		self:Tag(threat, "[kkui:threat]", "player")
		self.ThreatText = threat
	end

	-- Name first so it sits directly above health, then the aura panels on top.
	Build.Name(self, nameSize)
	Build.Auras(self, cfg)
end

Module.Styles.Target = function(self)
	local cfg = C.Unitframe.Target
	local castbar = C.Unitframe.Castbar

	BuildMirrored(self, cfg, 12, "target")

	-- Top of the centre column between the player and target frames, the player
	-- bar under it.
	local _, top = Module.CastColumn()
	Build.DetachedCastbar(self, "TargetCastbar", "Target Castbar", castbar.TargetWidth, castbar.TargetHeight, { "BOTTOM", UIParent, "BOTTOM", 0, top }, "right")
end

Module.Styles.Focus = function(self)
	local cfg = C.Unitframe.Focus
	local castbar = C.Unitframe.Castbar

	BuildMirrored(self, cfg, 11, "focus")

	-- Under the focus frame so it reads as focus and follows it when moved. The
	-- icon goes on the left, the focus target frame hangs below on the right.
	Build.DetachedCastbar(self, "FocusCastbar", "Focus Castbar", castbar.FocusWidth, castbar.FocusHeight, { "TOPRIGHT", self.Power or self.Health or self, "BOTTOMRIGHT", 0, -Module.GAP }, "left")
end
