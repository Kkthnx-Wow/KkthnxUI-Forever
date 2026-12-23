--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Units/Group.lua
	Purpose:
		Party and raid frames, and the party's pet and target bars. All are header
		children, so the header owns the spacing. What stands above a party frame
		(name strip, castbar) is counted in by Module.TopReach.

		Raid is the compact variant: the name sits on the health bar and the power bar
		is a thin strip along the bottom, without a number.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local UnitPowerType = UnitPowerType
local IsSecret = K.IsSecret
local math_max = math.max
local math_min = math.min

-- It fills from the top down to the power bar, or to the frame bottom when the
-- power bar is hidden.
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

-- oUF shows the bar on every power update before PostUpdate runs, so the hide
-- is applied every time. Only the health refit, which re-anchors, waits for a
-- real change.
local function SetRaidPowerShown(self, power, shown)
	power:SetShown(shown)
	if power.__shown == shown then
		return
	end
	power.__shown = shown
	RaidHealthFill(self, shown)
end

-- Only mana users keep the power bar. Fires from oUF's power PostUpdate, so it
-- tracks form and unit changes.
local function ManaPowerPostUpdate(power, unit)
	local self = power.__owner
	if not self then
		return
	end
	-- Checked for a secret before the comparison, which would throw on one. 0 is
	-- Enum.PowerType.Mana.
	local ptype = unit and UnitPowerType(unit)
	local isMana = not IsSecret(ptype) and ptype ~= nil and ptype == 0
	SetRaidPowerShown(self, power, isMana)
end

-- Only healers keep the power bar. The role can read secret when the unit's
-- identity is restricted, which counts as not a healer.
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

-- The health bar keeps to whatever its power mode showed last.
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

-- Read from the frame, which the header has sized by now, because the big raid
-- set is shorter than the setting.
function Module.RaidHealthHeight(self, cfg)
	local powerHeight, gap = Module.RaidPowerLayout(cfg)
	local frameHeight = self:GetHeight() or 0
	return frameHeight > 0 and (frameHeight - gap - powerHeight) or cfg.Height
end

-- The icons fit the health bar alone, as the power bar and its gap sit below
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
	-- Square, so as wide as the child is tall.
	if cfg.Portrait then
		-- "Default" follows the shared Portrait Style.
		local style = Module.UnitPortraitStyle(cfg)
		Build.Portrait(self, "left", Module.TotalHeight(cfg), style)
		Build.PortraitLevel(self)
	end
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
		Build.TopCastbar(self, 20)
	end
	if cfg.DispelHighlight then
		Build.DispelHighlight(self)
	end
	if cfg.BigDefensive then
		Build.BigDefensive(self, cfg.Height)
	end
	Build.AuraWatch(self, 8)
	-- Build.Indicators sets up threat, and Build.GroupIndicators the range fade.
end

Module.Styles.Raid = function(self)
	local cfg = Module.Config("Raid")
	self.__kkuiKey = "Raid"

	Module.EnableInteraction(self, "raid")

	local mode = cfg.PowerMode or "All"
	local powerHeight, gap = Module.RaidPowerLayout(cfg)
	self.__raidGap = gap

	-- No fixed height, so the health bar can fill down to the power bar or the
	-- whole frame.
	Build.Health(self)
	if powerHeight > 0 then
		Build.Power(self, powerHeight, gap, true)
		-- A thin strip on up to 40 frames, so it takes the regular power event and
		-- not the per-tick one the big frames use.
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

	-- The name moves to the left edge, so the first debuffs land past its end.
	-- Reserving room for them cut every name short even with no debuff up, since
	-- the client draws this font larger than asked.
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

-- Party and raid pets: a thin bar with the name on it, no power and no auras.
Module.Styles.PartyPet = function(self)
	Module.EnableInteraction(self, "partypet")

	Build.Health(self)
	RaidHealthFill(self, false)
	Build.NameCenter(self, 9, 0, "[kkui:namecolor][kkui:nameshort]")
	Build.Indicators(self, 10)
	Build.Range(self)
end

-- What each party member or main tank has targeted. A target has no unit events
-- of its own, so oUF polls these twice a second.
Module.Styles.PartyTarget = function(self)
	Module.EnableInteraction(self, "partytarget")

	Build.Health(self)
	RaidHealthFill(self, false)
	-- First name only, a player's surname does not fit at this width.
	Build.NameCenter(self, 10, 0, "[kkui:namecolor][kkui:firstname]")
	Build.Indicators(self, 10)
	Build.Range(self)
end
