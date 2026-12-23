--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Target.lua
	Purpose:
		Target and focus, the player frame mirrored: portrait on the right, name above
		health, debuffs above the name, buffs below (or above, by option), and a
		detached castbar. Focus is the same shape at a smaller size.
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
	Build.PvPIndicator(self, "right")
	if cfg.GroupStatus then
		Build.GroupStatus(self, "right")
	end
	if style == "target" and C.Unitframe.QuestieTargetIcon then
		Build.QuestieIcon(self)
	end
	Build.Range(self)

	-- Your threat on the target, on the free left end of the health bar.
	if style == "target" and C.Unitframe.Target.Threat then
		local threat = Module.NewText(self.Health, 11)
		threat:SetPoint("LEFT", self.Health, "LEFT", 3, 0)
		threat:SetJustifyH("LEFT")
		self:Tag(threat, "[kkui:threat]", "player")
	end

	-- The name goes first, so it sits directly above health and the auras on top.
	Build.Name(self, nameSize)
	Build.Auras(self, cfg)
end

Module.Styles.Target = function(self)
	local cfg = Module.Config("Target")
	self.__kkuiKey = "Target"

	BuildMirrored(self, cfg, 12, "target")

	-- Between the player and target frames, with the player bar under it.
	local _, top = Module.CastColumn()
	Build.DetachedCastbar(self, "TargetCastbar", "Target Castbar", "Target", { "BOTTOM", UIParent, "BOTTOM", 0, top }, "right")
end

Module.Styles.Focus = function(self)
	local cfg = Module.Config("Focus")
	self.__kkuiKey = "Focus"

	BuildMirrored(self, cfg, 11, "focus")

	-- Under the focus frame, so it follows it when moved. The icon goes on the
	-- left, as the focus target frame hangs below on the right.
	Build.DetachedCastbar(self, "FocusCastbar", "Focus Castbar", "Focus", { "TOPRIGHT", self, "BOTTOMRIGHT", 0, -Module.GAP }, "left")
end
