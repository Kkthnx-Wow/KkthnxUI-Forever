--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Group.lua
	Purpose:
		Party and raid. Both are header children, which means the header owns the
		spacing, so nothing here may stack outside the frame bounds. The name goes
		on the health bar, numbers go on the power bar, and the status icons take
		the health bar corners.

		Raid is the compact variant: health takes almost the whole frame and the
		power bar is a hairline along the bottom, so there is no room for numbers.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local UnitPowerType = UnitPowerType
local IsSecret = K.IsSecret
local math_max = math.max
local math_min = math.min

-- Anchor the raid health bar. It fills from the top down to the power bar when
-- power is shown, or to the frame bottom when it is not, so a hidden power bar
-- never leaves a dead gap.
local function RaidHealthFill(self, powerShown)
	local health, power = self.Health, self.Power
	local gap = self.__raidGap or 0
	health:ClearAllPoints()
	health:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
	health:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, 0)
	if powerShown and power then
		health:SetPoint("BOTTOMLEFT", power, "TOPLEFT", 0, gap)
		health:SetPoint("BOTTOMRIGHT", power, "TOPRIGHT", 0, gap)
	else
		health:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, 0)
		health:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, 0)
	end
end

-- Show or hide the raid power bar and refit health around it. oUF shows the bar
-- on every power update before PostUpdate runs, so the hide is applied every
-- time. Only the health refit, which re-anchors, waits for a real change.
local function SetRaidPowerShown(self, power, shown)
	power:SetShown(shown)
	if power.__shown == shown then
		return
	end
	power.__shown = shown
	RaidHealthFill(self, shown)
end

-- Mana-only mode. Show the power bar for mana users and let health fill for the
-- rest. Fires from oUF's power PostUpdate, so it tracks form and unit changes.
-- Enum.PowerType.Mana is 0, the type is guarded in case it ever reads secret.
local function ManaPowerPostUpdate(power, unit)
	local self = power.__owner
	if not self then
		return
	end
	-- Guard before comparing, not after. A secret cannot be compared at all, so
	-- "ptype == 0 and not IsSecret(ptype)" would have thrown on the comparison
	-- before ever reaching the check. Matches the nameplate caster test.
	local ptype = unit and UnitPowerType(unit)
	local isMana = not IsSecret(ptype) and ptype ~= nil and ptype == 0
	SetRaidPowerShown(self, power, isMana)
end

-- Healers-only mode. Same idea keyed on the assigned role, so healers keep their
-- mana bar and everyone else gets the full height for health. The role can read
-- secret when the unit's identity is restricted, which counts as not a healer.
local function HealerPowerPostUpdate(power, unit)
	local self = power.__owner
	if not self then
		return
	end
	local role = unit and UnitGroupRolesAssigned(unit)
	local isHealer = not IsSecret(role) and role ~= nil and role == "HEALER"
	SetRaidPowerShown(self, power, isHealer)
end

-- A role change fires no power event, so ask the power bar to run again.
local function HealerRoleRefresh(self)
	if self.Power and self.unit then
		self.Power:ForceUpdate()
	end
end

-- A new power bar height and gap on a built raid frame. The health bar keeps to
-- whatever its power mode showed last.
function Module.SizeRaidBars(self, cfg)
	local powerHeight, gap = Module.RaidPowerLayout(cfg)
	self.__raidGap = gap
	local power = self.Power
	if power then
		power:SetHeight(powerHeight)
	end
	RaidHealthFill(self, power and power.__shown ~= false)
end

-- With a health value on the bar the name moves up a little to share it.
local function RaidNameOffset(cfg)
	return cfg.HealthText and cfg.HealthText ~= "None" and 5 or 0
end

function Module.PlaceRaidName(self, cfg)
	local y = RaidNameOffset(cfg)
	self.Name:SetPoint("LEFT", self.Health, "LEFT", 3, y)
	self.Name:SetPoint("RIGHT", self.Health, "RIGHT", -3, y)
end

-- The health bar's own height on a raid frame. Read from the frame, which the
-- header has sized by now, because the big raid set is shorter than the setting.
function Module.RaidHealthHeight(self, cfg)
	local powerHeight, gap = Module.RaidPowerLayout(cfg)
	local frameHeight = self:GetHeight() or 0
	return frameHeight > 0 and (frameHeight - gap - powerHeight) or cfg.Height
end

-- The debuff icons fit the health bar alone, the power bar and its gap sit below
-- it. The second value is the width the row has, 2 in from each edge.
function Module.RaidDebuffSize(self, cfg)
	return math_max(8, math_min(cfg.DebuffSize or 16, Module.RaidHealthHeight(self, cfg) - 4)), cfg.Width - 4
end

Module.Styles.Party = function(self)
	local cfg = Module.Config("Party")
	self.__kkuiKey = "Party"

	Module.EnableInteraction(self, "party")

	Build.Health(self, cfg.Height)
	Build.Power(self, Module.PowerHeight(cfg))
	-- Square portrait hanging off the left, sized to the child's full height, with
	-- the member's level on the gradient strip above it, the way the target frame
	-- shows it.
	if cfg.Portrait then
		-- "Default" follows the shared Portrait Style.
		local style = Module.UnitPortraitStyle(cfg)
		Build.Portrait(self, "left", Module.TotalHeight(cfg), style)
		Build.PortraitLevel(self)
	end
	-- Name on the gradient strip above health, value centred on the bar.
	Build.Name(self, 11, "[kkui:namecolor][kkui:nameparty]|r[kkui:afkdnd]")
	Build.PartyHealthText(self, 11)
	Build.PowerText(self, 9)

	Build.Indicators(self, 14)
	Build.GroupIndicators(self, cfg)

	if cfg.Debuffs then
		-- Right side so they clear the left-hand portrait.
		Build.GroupDebuffs(self, 3, cfg.Height, "right")
	end
	if cfg.Castbar then
		-- A bar above the frame spanning the portrait and health width.
		Build.TopCastbar(self, 20)
	end
	if cfg.DispelHighlight then
		Build.DispelHighlight(self)
	end
	if cfg.BigDefensive then
		Build.BigDefensive(self, cfg.Height)
	end
	-- Corner heal-over-time dots for the player's tracked auras.
	Build.AuraWatch(self, 8)
	-- Threat and range fade are already set up, threat by Build.Indicators and the
	-- range fade by Build.GroupIndicators. The dispel colour still wins over threat.
end

Module.Styles.Raid = function(self)
	local cfg = Module.Config("Raid")
	self.__kkuiKey = "Raid"

	Module.EnableInteraction(self, "raid")

	local mode = cfg.PowerMode or "All"
	local powerHeight, gap = Module.RaidPowerLayout(cfg)
	self.__raidGap = gap

	-- Health is anchor-driven (no fixed height) so it can fill down to the power
	-- bar, or the whole frame when there is no power bar to show.
	Build.Health(self)
	if powerHeight > 0 then
		Build.Power(self, powerHeight, gap, true)
		-- A raid bar is a thin strip on up to 40 frames, so it takes the regular power
		-- event and not the per-tick one the big frames use.
		self.Power.frequentUpdates = false
		RaidHealthFill(self, true)
		if mode == "Mana" then
			self.Power.PostUpdate = ManaPowerPostUpdate
		elseif mode == "Healer" then
			self.Power.PostUpdate = HealerPowerPostUpdate
			self:RegisterEvent("PLAYER_ROLES_ASSIGNED", HealerRoleRefresh, true)
			self:RegisterEvent("GROUP_ROSTER_UPDATE", HealerRoleRefresh, true)
		end
	else
		RaidHealthFill(self, false)
	end

	-- Debuffs sit in the health bar's bottom right corner, sized to fit the bar.
	-- The name moves to the left edge, so the first debuffs land past its end
	-- and do not cover it. Reserving room for them cut every name short even
	-- with no debuff up, since the client draws this font larger than asked.
	Build.NameCenter(self, 10, RaidNameOffset(cfg), "[kkui:namecolor][kkui:nameshort]", cfg.Debuffs and 3 or nil)
	Build.RaidHealthText(self, 9, -6)
	Build.Indicators(self, 12)
	Build.GroupIndicators(self, cfg)

	if cfg.DispelHighlight then
		Build.DispelHighlight(self)
	end
	Build.AuraWatch(self, 7)
	if cfg.Debuffs then
		Build.RaidDebuffs(self, cfg.DebuffCount or 3, Module.RaidDebuffSize(self, cfg))
	end
	if cfg.BigDefensive then
		Build.BigDefensive(self, Module.RaidHealthHeight(self, cfg))
	end
end

-- Party pets. A thin bar with the name on it, no power and no auras, since the
-- point is seeing at a glance which pet is in trouble.
Module.Styles.PartyPet = function(self)
	Module.EnableInteraction(self, "partypet")

	Build.Health(self)
	RaidHealthFill(self, false)
	Build.NameCenter(self, 9, 0, "[kkui:namecolor][kkui:nameshort]")
	Build.Indicators(self, 10)
	Build.Range(self)
end

-- Party targets. What each member has targeted, one bar beside their row, so a
-- tank or healer sees what the group is hitting without clicking through them.
-- A target has no unit events of its own, oUF polls these twice a second.
Module.Styles.PartyTarget = function(self)
	Module.EnableInteraction(self, "partytarget")

	Build.Health(self)
	RaidHealthFill(self, false)
	-- First name only, a player's surname does not fit at this width.
	Build.NameCenter(self, 10, 0, "[kkui:namecolor][kkui:firstname]")
	Build.Indicators(self, 10)
	Build.Range(self)
end
