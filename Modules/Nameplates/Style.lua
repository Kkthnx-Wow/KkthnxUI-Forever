--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Style.lua
	Purpose:
		The nameplate look: a health bar whose soft shadow lights up on the
		current target, and a name and level line above it. Health is colored by
		reaction or class with a threat override.

		The shared style here also puts on the parts from Quest.lua, Castbar.lua
		and Auras.lua, and Module:ApplySettings brings built plates in line with
		the options.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local oUF = K.oUF
local CreateFrame = CreateFrame
local IsInGroup = IsInGroup
local IsInRaid = IsInRaid
local GetNumGroupMembers = GetNumGroupMembers
local UnitExists = UnitExists
local GetPartyAssignment = GetPartyAssignment
local AbbreviateNumbers = K.AbbreviateNumbers
local UnitHealth = UnitHealth
local UnitHealthMax = UnitHealthMax
local UnitLevel = UnitLevel
local UnitReaction = UnitReaction
local UnitPowerType = UnitPowerType
local UnitCanAttack = UnitCanAttack
local UnitHealthPercent = UnitHealthPercent
local UnitThreatSituation = UnitThreatSituation
local GetThreatStatusColor = GetThreatStatusColor
local UnitIsPlayer = UnitIsPlayer
local UnitIsTapDenied = UnitIsTapDenied
local UnitPlayerControlled = UnitPlayerControlled
local UnitClass = UnitClass
local UnitClassification = UnitClassification
local C_TooltipInfo = C_TooltipInfo
local UnitGUID = UnitGUID
local UnitClassBase = UnitClassBase
local UnitGroupRolesAssigned = UnitGroupRolesAssigned
local C_Texture = C_Texture
local strlower = string.lower
local strsplit = strsplit
local next = next
local tonumber = tonumber
local wipe = wipe
local floor = math.floor
local format = string.format
local pairs = pairs
local setmetatable = setmetatable
local InCombatLockdown = InCombatLockdown
local IsSecret = K.IsSecret

-- From Core.lua, Quest.lua, Castbar.lua and Auras.lua, which load first. Kept as
-- locals because several run on every health event of every plate.
local IsNameOnlyUnit = Module.IsNameOnlyUnit
local PlateIs = Module.PlateIs
local AnchorQuest = Module.AnchorQuest
local EnsureQuestWatcher = Module.EnsureQuestWatcher
local UpdateQuest = Module.UpdateQuest
local BuildCastbar = Module.BuildCastbar
local ConfigureCastbar = Module.ConfigureCastbar
local UpdateCastTarget = Module.UpdateCastTarget
local UpdateAimedGlow = Module.UpdateAimedGlow
local BuildCrowdControl = Module.BuildCrowdControl
local BuildDebuffs = Module.BuildDebuffs
local BuildEnemyBuffs = Module.BuildEnemyBuffs
local BuildPrivateAuras = Module.BuildPrivateAuras
local ConfigureAuraRows = Module.ConfigureAuraRows
local ConfigurePrivateAuras = Module.ConfigurePrivateAuras
local UpdateEnemyBuffs = Module.UpdateEnemyBuffs

-- Percent of health, never under 1 while the unit lives. Built once.
local percentCurve

local function PercentCurve()
	if not percentCurve then
		percentCurve = C_CurveUtil.CreateCurve()
		percentCurve:SetType(Enum.LuaCurveType.Linear)
		percentCurve:AddPoint(0, 0)
		percentCurve:AddPoint(0.0001, 1)
		percentCurve:AddPoint(0.01, 1)
		percentCurve:AddPoint(1, 100)
	end
	return percentCurve
end

-- The health text in the chosen format. Takes hidden numbers as well.
local function HealthValue(cur, percent)
	local mode = C.Nameplate.HealthFormat
	if mode == "Current" then
		return AbbreviateNumbers(cur)
	elseif mode == "Both" then
		return format("%s - %d%%", AbbreviateNumbers(cur), percent)
	end
	return format("%d%%", percent)
end
Module.HealthValue = HealthValue

-- Blank at full health to keep the bar clean, unless the player wants it there.
-- Enemy health is a secret number, which addon code cannot divide or compare.
-- There the client works out the percent, and FadeFullHealth hides it.
oUF.Tags.Methods["kkui:nphealth"] = function(unit)
	local cur = UnitHealth(unit)
	local max = UnitHealthMax(unit)
	if IsSecret(cur) or IsSecret(max) then
		return HealthValue(cur, UnitHealthPercent(unit, true, PercentCurve()))
	end
	if max == 0 or (cur == max and not C.Nameplate.HealthTextFull) then
		return ""
	end
	-- A unit still alive never reads 0%.
	local percent = floor(cur * 100 / max)
	if percent == 0 and cur > 0 then
		percent = 1
	end
	return HealthValue(cur, percent)
end
oUF.Tags.Events["kkui:nphealth"] = "UNIT_HEALTH UNIT_MAXHEALTH"

-- Alpha 1 below full health and 0 at full. Built once.
local fullHideCurve

local function FadeFullHealth(text, unit)
	if C.Nameplate.HealthTextFull then
		text:SetAlpha(1)
		return
	end
	if fullHideCurve == nil then
		fullHideCurve = C_CurveUtil.CreateCurve()
		fullHideCurve:SetType(Enum.LuaCurveType.Step)
		fullHideCurve:AddPoint(0, 1)
		fullHideCurve:AddPoint(1, 0)
	end
	text:SetAlpha(UnitHealthPercent(unit, true, fullHideCurve))
end

-- Class color for players, reaction color otherwise. Always colored, unlike the
-- unit frame tag, because a name-only plate has no bar to carry the color.
oUF.Tags.Methods["kkui:npnamecolor"] = function(unit)
	-- Every read here can be secret for an enemy player, and tainted code can
	-- neither branch on a secret nor index a table with it.
	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) then
		return ""
	end
	if isPlayer then
		local _, class = UnitClass(unit)
		-- A secret class token cannot key our color table, but the client's own
		-- class color lookup accepts it, so enemy players still get their color.
		if IsSecret(class) then
			local color = C_ClassColor.GetClassColor(class)
			if color then
				return color:GenerateHexColorMarkup()
			end
		elseif class then
			local color = oUF.colors.class[class]
			if color then
				return color:GenerateHexColorMarkup()
			end
		end
	else
		local reaction = K.UnitReactionIndex(unit)
		local color = reaction and oUF.colors.reaction[reaction]
		if color then
			return color:GenerateHexColorMarkup()
		end
	end
	return ""
end
oUF.Tags.Events["kkui:npnamecolor"] = "UNIT_NAME_UPDATE UNIT_FACTION"

-- Unit level for the plate name, difficulty-colored. Blank when secret, and on
-- name-only plates when their level is switched off.
oUF.Tags.Methods["kkui:nplevel"] = function(unit)
	if C.Nameplate.FriendlyLevel == false and IsNameOnlyUnit(unit) then
		return ""
	end
	local level = UnitLevel(unit)
	if IsSecret(level) or not level then
		return ""
	end
	if level <= 0 then
		return K.ColorText("negative", "??") .. " "
	end
	-- Colored by difficulty when attackable, the same as the unit frames.
	local color = K.UnitDifficultyColor(unit)
	if color then
		return K.RGBToHex(color.r, color.g, color.b) .. level .. "|r "
	end
	return level .. " "
end
oUF.Tags.Events["kkui:nplevel"] = "UNIT_LEVEL PLAYER_LEVEL_UP UNIT_FACTION"

-- An NPC's title, such as Butcher or Flight Master, is the second line of its
-- tooltip when that line is not the level line. Kept per NPC ID, since every
-- copy of an NPC shares one title. A tooltip that has not loaded yet is not
-- cached, so the next update tries again.
local LEVEL_TEXT = _G.LEVEL
local npcTitles = {}
local npcTitleCount = 0
local MAX_NPC_TITLES = 400

local function NPCID(unit)
	local guid = UnitGUID(unit)
	if IsSecret(guid) or not guid then
		return nil
	end
	local kind, _, _, _, _, id = strsplit("-", guid)
	if kind == "Creature" or kind == "Vehicle" then
		return tonumber(id)
	end
end

local function NPCTitle(unit)
	local id = NPCID(unit)
	if not id then
		return nil
	end
	local cached = npcTitles[id]
	if cached ~= nil then
		return cached or nil
	end
	if not (C_TooltipInfo and C_TooltipInfo.GetUnit) then
		return nil
	end
	local data = C_TooltipInfo.GetUnit(unit)
	local line = data and data.lines and data.lines[2]
	local text = line and line.leftText
	if IsSecret(text) or not text then
		return nil
	end
	local title = false
	-- The line's own type first. Some languages write the level line without the
	-- word as LEVEL spells it.
	local lineTypes = Enum.TooltipDataLineType
	local isLevel = lineTypes and lineTypes.UnitLevel and line.type == lineTypes.UnitLevel
	-- A pet's owner ("Anna's Pet") is no title either.
	local isOwner = lineTypes and lineTypes.UnitOwner and line.type == lineTypes.UnitOwner
	if text ~= "" and not isLevel and not isOwner and not (LEVEL_TEXT and text:find(LEVEL_TEXT, 1, true)) then
		title = text
	end
	if npcTitleCount >= MAX_NPC_TITLES then
		wipe(npcTitles)
		npcTitleCount = 0
	end
	npcTitles[id] = title
	npcTitleCount = npcTitleCount + 1
	return title or nil
end

-- Guild name in angle brackets for players, the title in angle brackets for an
-- NPC that has one, blank for everyone else.
oUF.Tags.Methods["kkui:npguild"] = function(unit)
	if UnitIsPlayer(unit) then
		local guild = GetGuildInfo(unit)
		if not IsSecret(guild) and guild then
			return "<" .. guild .. ">"
		end
		return ""
	end
	local title = NPCTitle(unit)
	return title and ("<" .. title .. ">") or ""
end
oUF.Tags.Events["kkui:npguild"] = "UNIT_NAME_UPDATE"

-- Border color of the current target's plate.
local TARGET_ACCENT = { 1, 0.9, 0.2 }

-- Runs on every health event of every plate, so the border is only repainted
-- when its color changes.
local function PaintShadow(shadow, r, g, b)
	if shadow.__r == r and shadow.__g == g and shadow.__b == b then
		return
	end
	shadow.__r, shadow.__g, shadow.__b = r, g, b
	shadow:SetBackdropBorderColor(r, g, b, 1)
end

-- The plate last painted in the focus color, so a focus change repaints only the
-- plate that loses it and the one that gains it. The health color sets it too,
-- for a focus that leaves view and comes back on a different plate.
local focusPlate

-- The shadow shows the accent when this plate is your target, a threat color
-- when you hold or are pulling aggro, and black otherwise.
local function UpdateTargetHighlight(self)
	local unit = self.unit

	-- Name-only plates carry no shadow to tint, so the name-select glow is the
	-- target cue there.
	local db = C.Nameplate
	local wanted = unit and (db.TargetHighlight or db.TargetArrows ~= "Off")
	-- Kept for the arrows, which are placed after the icons beside the bar.
	self.__isTarget = wanted and (self.__previewTarget or PlateIs(self, "target")) or false
	local showTarget = db.TargetHighlight and self.__isTarget or false
	-- A badge carries its own target ring.
	if self.__badge then
		if self.NameSelect then
			self.NameSelect:Hide()
		end
		Module.PaintBadgeTarget(self, showTarget)
		return
	end
	if self.__nameOnly then
		if self.NameSelect then
			self.NameSelect:SetShown(showTarget)
		end
		return
	end

	-- A plate with a bar has its target cue on the shadow. The name glow is taken
	-- down here because a target change does not go through UpdateNameOnly.
	if self.NameSelect then
		self.NameSelect:Hide()
	end

	local shadow = self.KKUI_Shadow
	if not shadow then
		return
	end

	if showTarget then
		PaintShadow(shadow, TARGET_ACCENT[1], TARGET_ACCENT[2], TARGET_ACCENT[3])
		return
	end

	if C.Nameplate.ThreatColor and unit then
		-- Role-aware like the threat fill: a tank holding aggro (3) is the good
		-- case and gets no warning ring, a tank losing it (2) does.
		local status = UnitThreatSituation("player", unit)
		if not IsSecret(status) and status and status >= 2 and not (status == 3 and K.PlayerIsTank()) then
			local r, g, b = GetThreatStatusColor(status)
			PaintShadow(shadow, r, g, b)
			return
		end
	end

	PaintShadow(shadow, 0, 0, 0)
end
Module.UpdateTargetHighlight = UpdateTargetHighlight

local function UpdateClassification(self)
	local icon = self.Classification
	if not icon then
		return
	end
	local class = self.unit and UnitClassification(self.unit)
	local kind = false
	if not IsSecret(class) then
		if class == "worldboss" or class == "elite" then
			kind = "gold"
		elseif class == "rareelite" or class == "rare" then
			kind = "silver"
		end
	end
	-- This runs on every health event of every plate, and most events leave the
	-- kind as it was, so the icon is only touched when it changes.
	if icon.__kind == kind then
		return
	end
	icon.__kind = kind
	if kind then
		icon:SetAtlas(kind == "gold" and "nameplates-icon-elite-gold" or "nameplates-icon-elite-silver")
		icon:Show()
	else
		icon:Hide()
	end
end

-- The name sits centered on a dark strip above the bar. It may run a little
-- wider than the bar, but without a limit a long name spreads over the next
-- plate. Also used when a plate leaves name-only mode, so a recycled plate gets
-- both edges back.
local function AnchorBarName(self)
	local strip = self.NameStrip and self.NameStrip.Holder
	self.Name:ClearAllPoints()
	self.Name:SetPoint("LEFT", strip or self.Health, "LEFT", -24, 0)
	self.Name:SetPoint("RIGHT", strip or self.Health, "RIGHT", 24, 0)
end

-- Friendly units in name-only mode drop the bars and show the name over a soft
-- shadow. Every piece gets an explicit state, so a recycled plate never keeps a
-- leftover shadow or hidden bar.
local function UpdateNameOnly(self)
	local friendly
	if self.__previewNameOnly ~= nil then
		-- The preview plates stand in for a unit type the player is not.
		friendly = self.__previewNameOnly
	else
		friendly = IsNameOnlyUnit(self.unit)
	end
	-- A totem or minion badge (Extras.lua) takes the place of both the bar and
	-- the name, and counts as name-only for everything that hides with the bar.
	local badge = Module.UpdateBadge and Module.UpdateBadge(self) or false
	self.__badge = badge
	self.__nameOnly = friendly or badge
	local bars = not friendly and not badge

	-- Everything below depends only on friendly and badge, so a plate already in
	-- this state has nothing to do. The bar is checked too, because oUF shows it
	-- again when it releases a plate that served a widget-only or game object
	-- unit.
	if self.__nameApplied == friendly and self.__badgeApplied == badge and self.Health:IsShown() == bars then
		return
	end
	local hadBars = not self.__nameApplied and not self.__badgeApplied
	self.__nameApplied = friendly
	self.__badgeApplied = badge

	self.Health:SetShown(bars)
	if self.KKUI_Shadow then
		self.KKUI_Shadow:SetShown(bars)
	end
	-- The oUF castbar hides itself when idle and shows on cast start, so it is
	-- only ever forced off. Forced on, an empty bar would sit on every plate that
	-- is not casting.
	if self.Castbar then
		if not bars then
			self.Castbar:Hide()
		elseif not hadBars and self.Castbar.ForceUpdate and self:IsElementEnabled("Castbar") then
			-- A name on its own has no cast bar, so a cast that is already running
			-- gets one now that the plate has a bar.
			self.Castbar:ForceUpdate()
		end
	end
	if self.HealthText then
		self.HealthText:SetShown(bars)
	end
	if self.NameStrip then
		self.NameStrip:SetShown(bars)
	end
	self.Name:SetShown(not badge)
	if self.NameShadow then
		self.NameShadow:SetShown(friendly and not badge)
	end
	-- On a bar the guild line would overlap.
	if self.GuildName then
		self.GuildName:SetShown(friendly and not badge)
	end

	-- A pooled plate that was a hovered or targeted friendly would keep its glow
	-- on a hostile unit, so both glows and the hover watcher are cleared.
	if bars or badge then
		if self.NameHover then
			self.NameHover:Hide()
		end
		if self.NameSelect then
			self.NameSelect:Hide()
		end
		self:SetScript("OnUpdate", nil)
	end

	-- The name moves to the plate center when the bar is gone. This runs on every
	-- health event, so the anchor is only written when the state changed.
	if self.__nameAnchored ~= friendly then
		self.__nameAnchored = friendly
		if friendly then
			self.Name:ClearAllPoints()
			self.Name:SetPoint("CENTER", self, "CENTER", 0, 0)
		else
			AnchorBarName(self)
		end
		-- The hidden bar keeps its full width, so the marker follows the name text.
		AnchorQuest(self)
	end
end

-- A tint over the filled part of an enemy's health bar once its health drops
-- under the chosen percent. Enemy health is a secret number in instances, so
-- nothing is compared. A curve turns the health fraction into an alpha for the
-- texture.
local executeCurve
local EXECUTE_ALPHA = 0.55
Module.EXECUTE_ALPHA = EXECUTE_ALPHA
local function GetExecuteCurve()
	if executeCurve == nil then
		executeCurve = false
		local range = C.Nameplate.ExecuteRange or 0
		if range > 0 and C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
			local ratio = range / 100
			local curve = C_CurveUtil.CreateCurve()
			curve:SetType(Enum.LuaCurveType.Linear)
			curve:AddPoint(0, EXECUTE_ALPHA)
			curve:AddPoint(ratio, EXECUTE_ALPHA)
			-- A short ramp past the threshold rather than a hard edge.
			curve:AddPoint(math.min(ratio + 0.004, 1), 0)
			curve:AddPoint(1, 0)
			executeCurve = curve
		end
	end
	return executeCurve or nil
end

local function UpdateExecute(self, unit)
	local tint = self.ExecuteTint
	if not tint then
		return
	end
	local curve = GetExecuteCurve()
	local canAttack = curve and UnitCanAttack("player", unit)
	local attackable = not IsSecret(canAttack) and canAttack == true
	if attackable then
		tint:SetAlpha(UnitHealthPercent(unit, true, curve))
	else
		tint:SetAlpha(0)
	end
	if self.ExecuteMark then
		self.ExecuteMark:SetShown(attackable)
	end
end

-- Class icon beside a friendly player's name on a name-only plate, or the role
-- icon for a group member who is tank or healer. Forever cannot read another
-- player's spec.
-- The role art matches the group tools tally and the group unit frames.
local ROLE_ATLAS = {
	TANK = "icons_16x16_tank",
	HEALER = "icons_16x16_heal",
}

local function UpdateClassIcon(self)
	local icon = self.ClassIcon
	if not icon then
		return
	end
	local unit = self.unit
	local isPlayer = self.__nameOnly and unit and UnitIsPlayer(unit)
	if IsSecret(isPlayer) or not isPlayer then
		if icon.__key then
			icon.__key = nil
			icon:Hide()
		end
		return
	end
	local guid = UnitGUID(unit)
	local role = UnitGroupRolesAssigned(unit)
	-- A reused plate must not keep the last unit's icon when this one is hidden.
	if IsSecret(guid) or IsSecret(role) or not guid then
		if icon.__key then
			icon.__key = nil
			icon:Hide()
		end
		return
	end
	-- Two fields, not one joined string, which would be a new string on every
	-- health event. __key holds the GUID, so clearing it alone still forces a
	-- redraw.
	if icon.__key == guid and icon.__role == role then
		return
	end
	icon.__key, icon.__role = guid, role

	local atlas = ROLE_ATLAS[role]
	if not atlas then
		local class = UnitClassBase(unit)
		atlas = not IsSecret(class) and class and ("classicon-" .. strlower(class))
	end
	if atlas and C_Texture.GetAtlasInfo(atlas) then
		icon:SetAtlas(atlas)
		icon:Show()
	else
		icon:Hide()
	end
end

-- A role change keeps the same unit, so the cached look has to be dropped.
local function OnRosterChanged(self)
	if self.ClassIcon then
		self.ClassIcon.__key = nil
		UpdateClassIcon(self)
	end
end

local function PostUpdateHealth(health, unit)
	local self = health.__owner
	if not self then
		return
	end
	if self.HealthText then
		FadeFullHealth(self.HealthText, unit)
	end
	-- Profile.lua times each step while it runs.
	local run = Module.ProfileRun
	if run then
		run("health: execute", UpdateExecute, self, unit)
		run("health: name only", UpdateNameOnly, self)
		run("health: enemy buffs", UpdateEnemyBuffs, self)
		run("health: class icon", UpdateClassIcon, self)
		run("health: target highlight", UpdateTargetHighlight, self)
		run("health: classification", UpdateClassification, self)
		run("health: quest", UpdateQuest, self)
		run("health: target arrows", Module.UpdateTargetArrows, self)
		return
	end
	UpdateExecute(self, unit)
	-- Name-only first. The target highlight reads self.__nameOnly.
	UpdateNameOnly(self)
	UpdateEnemyBuffs(self)
	UpdateClassIcon(self)
	UpdateTargetHighlight(self)
	UpdateClassification(self)
	UpdateQuest(self)
	Module.UpdateTargetArrows(self)
end

local function RepaintPlate(plate)
	local frame = plate and plate.unitFrame
	if frame and frame.unit and frame.Health then
		frame.Health:ForceUpdate()
	end
end

-- Registered once on the module (Core.lua) while Focus Color is on. If the old
-- plate shows another unit by now, it is only repainted in its own color.
function Module:OnFocusChanged()
	local get = C_NamePlate and C_NamePlate.GetNamePlateForUnit
	local plate = get and get("focus") or nil
	local old = focusPlate
	focusPlate = plate
	if old and old ~= plate then
		RepaintPlate(old)
	end
	RepaintPlate(plate)
end

-- Unitless oUF event, fired on every plate. Without it the old plate keeps the
-- accent and the new one only gets it on its next health event.
local function OnTargetChanged(self)
	UpdateTargetHighlight(self)
	-- Progress text can be target-only, so refresh it when the target changes.
	UpdateQuest(self)
	Module.UpdateTargetArrows(self)
end

-- Name-only hover glow. UPDATE_MOUSEOVER_UNIT fires when the cursor gains a
-- unit, but not reliably when it moves off to empty space, so the lit glow is
-- polled on a throttle. The watcher unhooks itself.
local HOVER_THROTTLE = 0.1

local function IsHovered(self)
	local unit = self.unit
	return self.__nameOnly and not self.__badge and unit and PlateIs(self, "mouseover") or false
end

local function HoverWatch(self, elapsed)
	self.__hoverElapsed = (self.__hoverElapsed or 0) + elapsed
	if self.__hoverElapsed < HOVER_THROTTLE then
		return
	end
	self.__hoverElapsed = 0
	if not IsHovered(self) then
		self.NameHover:Hide()
		self:SetScript("OnUpdate", nil)
	end
end

-- The game keeps the same plate when a unit turns hostile or friendly (a duel,
-- a mob that aggros), and health only repaints its color then. Name-only mode,
-- the buff row and the class icon live in the health PostUpdate, so it is run.
local function OnFactionChanged(self, _, unit)
	if unit == self.unit and self.Health then
		-- A minion badge depends on whether the unit can be attacked.
		if Module.ResetBadge then
			Module.ResetBadge(self)
		end
		self.__reaction = K.UnitReactionIndex(unit)
		self.Health:ForceUpdate()
		-- The objective icon is a sword or a speech bubble by side.
		if self.QuestIcon then
			Module.ForgetQuestUnit(unit)
			UpdateQuest(self)
		end
		-- A unit that turned hostile may need the range poll again.
		if Module.WakeRangeFade then
			Module.WakeRangeFade()
		end
	end
end

local function OnMouseover(self)
	-- This event fires on every plate each time the pointer crosses a unit, and
	-- only a name-only plate has a hover glow.
	if not self.NameHover or not self.__nameOnly or self.__badge then
		return
	end
	if IsHovered(self) then
		self.NameHover:Show()
		self.__hoverElapsed = 0
		self:SetScript("OnUpdate", HoverWatch)
	else
		self.NameHover:Hide()
		self:SetScript("OnUpdate", nil)
	end
end

-- Custom unit colors

-- { r, g, b } by NPC ID, rebuilt from the options so a change applies without a
-- reload.
K.NameplateCustomColors = {}

function K.BuildNameplateColors()
	wipe(K.NameplateCustomColors)
	local list = C.Nameplate and C.Nameplate.CustomColors
	if list then
		for npcID, color in pairs(list) do
			K.NameplateCustomColors[npcID] = color
		end
	end
end

-- A unit counts as a caster when it runs on mana, the one signal the API gives
-- for a nameplate unit. Read on each color update, so a recycled plate never
-- keeps a stale role.
local function PlateIsCaster(unit)
	local power = UnitPowerType and UnitPowerType(unit)
	return not IsSecret(power) and power ~= nil and power == 0
end

local customColors = K.NameplateCustomColors

-- A tank sees red on every mob it does not hold. One that another tank holds
-- gets its own calm color, so a loose mob still stands out. A tank is a group
-- member with the tank role or the raid main tank assignment, and a secret
-- answer counts as no.
-- The mob's target cannot be asked: "nameplate1target" is secret in dungeons and
-- raids, while a group member's threat on a plate is not.
local OFFTANK_COLOR = { 0.3, 0.55, 0.9 }

local groupTanks

function Module.ForgetGroupTanks()
	groupTanks = nil
end

local function GroupTanks()
	if groupTanks then
		return groupTanks
	end
	groupTanks = {}
	local prefix, count = "party", 4
	if IsInRaid() then
		prefix, count = "raid", GetNumGroupMembers()
	end
	for index = 1, count do
		local unit = prefix .. index
		if UnitExists(unit) then
			local role, mainTank = UnitGroupRolesAssigned(unit), GetPartyAssignment("MAINTANK", unit)
			if not IsSecret(role) and role == "TANK" or not IsSecret(mainTank) and mainTank == true then
				groupTanks[#groupTanks + 1] = unit
			end
		end
	end
	return groupTanks
end

-- Asked only while the player's own threat on the mob is 0, so the player being
-- one of these tanks does no harm.
local function MobOnOtherTank(unit)
	if not IsInGroup() then
		return false
	end
	for _, tank in ipairs(GroupTanks()) do
		local status = UnitThreatSituation(tank, unit)
		if not IsSecret(status) and status and status >= 2 then
			return true
		end
	end
	return false
end

-- Runs after oUF's own coloring. The first match wins: the custom list, your
-- focus, the gray of a tapped mob, the class or reaction color of a player, the
-- threat color, the caster or melee color, then the reaction color.
local function CustomHealthColor(health, unit)
	-- This runs on every health tick of every plate. The custom list is usually
	-- empty, and then the GUID is never split.
	local npcID = next(customColors) ~= nil and NPCID(unit)
	local custom = npcID and customColors[npcID]
	if custom then
		health:SetStatusBarColor(custom[1], custom[2], custom[3])
		return
	end

	-- So a crowd control or interrupt target is easy to find again. Below the
	-- custom list, which the player set per mob.
	if C.Nameplate.FocusHighlight then
		if PlateIs(health.__owner, "focus") then
			focusPlate = health.__owner:GetParent()
			local c = C.Nameplate.FocusColor
			health:SetStatusBarColor(c[1], c[2], c[3])
			return
		end
	end

	-- A mob someone else tagged keeps the gray oUF gave it, the same as the target
	-- frame. Same test as oUF, guarded because either read can be secret.
	local controlled = UnitPlayerControlled(unit)
	if not IsSecret(controlled) and not controlled then
		local tapDenied = UnitIsTapDenied(unit)
		if not IsSecret(tapDenied) and tapDenied then
			local tapped = oUF.colors and oUF.colors.tapped
			if tapped then
				health:SetStatusBarColor(tapped:GetRGB())
				return
			end
		end
	end

	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) or isPlayer then
		return
	end

	-- Can be secret for an enemy. Read once for the role color and the threat
	-- fill.
	local threat = C.Nameplate.ThreatHealthColor and UnitThreatSituation("player", unit)
	if IsSecret(threat) then
		threat = nil
	end
	-- Only a threat state that has a color wins. Status 0 on a non-tank has none,
	-- so the role color still shows there.
	local isTank = threat and K.PlayerIsTank()
	local threatColor = threat and K.ThreatFillColor(threat, isTank)
	if isTank and threat == 0 and MobOnOtherTank(unit) then
		threatColor = OFFTANK_COLOR
	end
	if C.Nameplate.RoleColors and not threatColor then
		local reaction = UnitReaction(unit, "player")
		-- Hostile only. A neutral mob keeps its yellow, or it reads as one that attacks.
		if not IsSecret(reaction) and reaction and reaction <= 3 then
			local c = PlateIsCaster(unit) and C.Nameplate.CasterColor or C.Nameplate.MeleeColor
			if c then
				health:SetStatusBarColor(c[1], c[2], c[3])
				return
			end
		end
	end

	if threatColor then
		health:SetStatusBarColor(threatColor[1], threatColor[2], threatColor[3])
		return
	end

	local reaction = K.UnitReactionIndex(unit)
	if reaction then
		local c = oUF.colors.reaction[reaction]
		if c then
			health:SetStatusBarColor(c:GetRGB())
			return
		end
	end

	-- A secret reaction gets the hostile color, not oUF's stock green.
	local hostile = oUF.colors and oUF.colors.reaction and oUF.colors.reaction[2]
	if hostile then
		health:SetStatusBarColor(hostile:GetRGB())
	end
end

-- Threat can change while health does not, such as a tank losing a mob at full
-- health. The fill only reads threat with the threat fill option on, so without
-- it only the shadow needs the repaint.
local function OnThreatChanged(self, _, unit)
	if unit ~= self.unit or not self.Health then
		return
	end
	if C.Nameplate.ThreatHealthColor then
		CustomHealthColor(self.Health, unit)
	end
	UpdateTargetHighlight(self)
end

-- A mob that starts fighting you turns from orange to red, and this event is the
-- only word of it while its health stays full. A change of side gets the same
-- pass as UNIT_FACTION, and its name is colored again.
local function OnFlagsChanged(self, event, unit)
	if unit ~= self.unit or not self.Health then
		return
	end
	local reaction = K.UnitReactionIndex(unit)
	if reaction ~= self.__reaction or IsNameOnlyUnit(unit) ~= self.__nameApplied then
		OnFactionChanged(self, event, unit)
		self:UpdateTags()
		return
	end
	CustomHealthColor(self.Health, unit)
	Module.UpdateTargetArrows(self)
end

-- Element builders

-- Each Configure function below sets everything its options decide, for a new
-- plate and for one already built (Module:ApplySettings). A part an option turns
-- on is built the first time it is wanted and kept after that.

local function ConfigureHealthText(self, db)
	local hp = self.__healthText
	if not db.ShowHealthText then
		if hp and self.HealthText then
			self.HealthText = nil
			self:Untag(hp)
			hp:Hide()
		end
		return
	end
	if not hp then
		hp = self.Health:CreateFontString(nil, "OVERLAY")
		hp:SetPoint("CENTER", self.Health, "CENTER", 0, 0)
		hp:SetJustifyH("CENTER")
		self.__healthText = hp
	end
	K.SetFont(hp, db.NameSize - 1, K.FontOutlineStyle())
	if self.HealthText ~= hp then
		self:Tag(hp, "[kkui:nphealth]")
		self.HealthText = hp
		hp:SetShown(self.Health:IsShown())
	end
end

-- With the range at zero an existing tint stays at alpha 0, see UpdateExecute.
local function ConfigureExecute(self, db)
	local range = db.ExecuteRange or 0
	if range <= 0 then
		return
	end
	local health = self.Health
	local tint, mark = self.ExecuteTint, self.ExecuteMark
	if not tint then
		tint = health:CreateTexture(nil, "OVERLAY", nil, 1)
		tint:SetAllPoints(health:GetStatusBarTexture())
		self.ExecuteTint = tint
		-- A thin tick where the threshold sits, so you can see the tint coming.
		mark = health:CreateTexture(nil, "OVERLAY", nil, 2)
		mark:SetColorTexture(1, 1, 1, 0.6)
		mark:SetWidth(2 * K.Mult)
		mark:Hide()
		self.ExecuteMark = mark
	end
	local color = db.ExecuteColor or { 0.6, 0.3, 1 }
	tint:SetColorTexture(color[1], color[2], color[3], 1)
	tint:SetAlpha(0)
	local x = floor(db.Width * range / 100)
	mark:ClearAllPoints()
	mark:SetPoint("TOP", health, "TOPLEFT", x, 0)
	mark:SetPoint("BOTTOM", health, "BOTTOMLEFT", x, 0)
end

local function ConfigureHealth(self, db)
	self.Health:SetSize(db.Width, db.Height)
	self.Health.colorClass = db.ClassColor
	ConfigureExecute(self, db)
	ConfigureHealthText(self, db)
end

local function BuildHealth(self)
	local health = CreateFrame("StatusBar", nil, self)
	health:SetStatusBarTexture(K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
	-- oUF points `self` at the whole nameplate base, so the health bar gets its
	-- own size (ConfigureHealth) and is centered.
	health:SetPoint("CENTER", self, "CENTER", 0, 0)
	health.colorReaction = true
	-- oUF's threat coloring grays the bar at threat status 0 (group DPS with no
	-- aggro). CustomHealthColor and the shadow color threat instead.
	health.colorThreat = false
	health.colorTapping = true
	health.colorDisconnected = true
	health.PostUpdate = PostUpdateHealth
	health.PostUpdateColor = CustomHealthColor

	local bg = health:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0.12, 0.12, 0.12, 0.9)
	health.bg = bg
	self.Health = health

	-- Soft shadow instead of the hard border. Its color doubles as the
	-- target highlight and threat cue (see UpdateTargetHighlight).
	K.CreateShadow(health)
	self.KKUI_Shadow = health.KKUI_Shadow

	ConfigureHealth(self, C.Nameplate)
end

local function ConfigureName(self, db)
	local size = db.NameSize
	self.NameStrip.Holder:SetHeight(size + 6)
	K.SetFont(self.Name, size, K.FontOutlineStyle())
	if self.GuildName then
		K.SetFont(self.GuildName, size - 2, K.FontOutlineStyle())
	end
end

local function BuildName(self)
	-- The strip, the same color and alpha the unit frame name strips use.
	local strip = K.CreateTextShade(self, "BACKGROUND", -2)
	strip.Holder:SetPoint("LEFT", self.Health, "LEFT", 0, 0)
	strip.Holder:SetPoint("RIGHT", self.Health, "RIGHT", 0, 0)
	strip.Holder:SetPoint("BOTTOM", self.Health, "TOP", 0, 1)
	strip:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	strip:Show()
	self.NameStrip = strip

	local name = self:CreateFontString(nil, "OVERLAY")
	self.Name = name
	ConfigureName(self, C.Nameplate)
	AnchorBarName(self)
	name:SetWordWrap(false)
	name:SetJustifyH("CENTER")
	-- Colored through the tag, so it updates on name and faction events, not only
	-- when the health bar recolors.
	self:Tag(name, "[kkui:nplevel][kkui:npnamecolor][kkui:name]")

	-- Hover and target shades behind the name, only shown in name-only mode.
	local hover = K.CreateTextShade(self, "ARTWORK", 1)
	hover:SetRegion(name, 10, 4)
	hover:SetColor(K.Colors.accent[1], K.Colors.accent[2], K.Colors.accent[3], K.GradientAlpha.lineSoft)
	self.NameHover = hover

	local selectShade = K.CreateTextShade(self, "ARTWORK", 2)
	selectShade:SetRegion(name, 10, 4)
	-- Weaker than the hover shade: on the full one a green name was hard to read.
	selectShade:SetColor(TARGET_ACCENT[1], TARGET_ACCENT[2], TARGET_ACCENT[3], K.GradientAlpha.lineSoft * 0.7)
	self.NameSelect = selectShade

	-- Guild name or NPC title under the name. An empty tag shows nothing.
	if C.Nameplate.ShowGuildName then
		local guild = self:CreateFontString(nil, "OVERLAY")
		K.SetFont(guild, C.Nameplate.NameSize - 2, K.FontOutlineStyle())
		guild:SetPoint("TOP", name, "BOTTOM", 0, -2)
		guild:SetTextColor(K.Colors.muted[1], K.Colors.muted[2], K.Colors.muted[3])
		self:Tag(guild, "[kkui:npguild]")
		self.GuildName = guild
	end
end

local function ConfigureIndicators(self, db)
	local size = db.NameSize
	local icon = self.__classification
	if db.ShowClassification then
		if not icon then
			-- Off the left end of the bar, mirroring the quest marker on the right.
			-- The name's strip is wider than its text, so an icon hung off the name
			-- would float away from a short one.
			icon = self.Health:CreateTexture(nil, "OVERLAY")
			icon:SetPoint("RIGHT", self.Health, "LEFT", -1, 0)
			icon:Hide()
			self.__classification = icon
		end
		icon:SetSize(size + 6, size + 6)
		self.Classification = icon
	elseif icon then
		self.Classification = nil
		icon.__kind = nil
		icon:Hide()
	end

	local quest = self.QuestIcon
	if quest then
		K.SetFont(self.QuestCount, size, K.FontOutlineStyle())
		if not quest.__typeArt then
			quest:SetSize(size + 8, size + 8)
		end
		-- Sizes the objective type icons, which follow the bar or the name.
		AnchorQuest(self)
	end

	if self.ClassIcon then
		self.ClassIcon:SetSize(size + 2, size + 2)
	end
end

-- Created here only. PostUpdateHealth decides when they show.
local function BuildIndicators(self)
	local db = C.Nameplate

	if db.ShowQuestIcon then
		-- The same plain quest mark the bags put on quest items. Its own holder
		-- keeps it above the bar and visible on name-only plates, where the bar is
		-- hidden.
		local holder = CreateFrame("Frame", nil, self)
		holder:SetFrameLevel(self.Health:GetFrameLevel() + 3)
		holder:SetSize(1, 1)
		holder:SetPoint("LEFT", self.Health, "RIGHT", 0, 0)

		local quest = holder:CreateTexture(nil, "OVERLAY")
		quest:SetAtlas("QuestNormal")
		quest:Hide()
		self.QuestIcon = quest

		-- Objective count beside the marker, placed with it by AnchorQuest.
		self.QuestCount = holder:CreateFontString(nil, "OVERLAY")
	end

	-- Class or role icon just left of the name, on name-only player plates.
	-- The same height as the name text, so it adds no height to the plate.
	if db.FriendlyNameOnly and db.FriendlyClassIcon then
		local icon = self:CreateTexture(nil, "OVERLAY")
		icon:SetPoint("RIGHT", self.Name, "LEFT", -3, 0)
		icon:Hide()
		self.ClassIcon = icon
	end

	-- Soft shade that keeps a bare name readable over the world.
	if db.FriendlyNameOnly then
		local shade = K.CreateTextShade(self, "BACKGROUND", -1)
		shade:SetRegion(self.Name, 12, 3)
		shade:SetColor(0, 0, 0, K.GradientAlpha.wash)
		self.NameShadow = shade
	end

	ConfigureIndicators(self, db)
end

-- Shared style

-- The soft target icon (Core.lua hands it to the plate on each spawn) takes the
-- spot above the name, or moves beside the raid marker when one is up. The icon
-- is Blizzard's and moves between plates, so its state is kept per icon in this
-- weak table, not on Blizzard's frame. The state includes the plate frame the
-- icon came with, so Core.lua can hand the stock anchor back on removal.
Module.SoftIconState = setmetatable({}, { __mode = "k" })

function Module.AnchorSoftIcon(self)
	local icon = self.KKUI_SoftIcon
	if not icon or icon:IsForbidden() then
		return
	end
	local raid = self.RaidTargetIndicator
	local beside = raid and raid:IsShown() or false
	local state = Module.SoftIconState[icon]
	if not state then
		state = {}
		Module.SoftIconState[icon] = state
	end
	if state.plate == self and state.beside == beside then
		return
	end
	state.plate, state.beside = self, beside
	icon:ClearAllPoints()
	if beside then
		icon:SetPoint("RIGHT", raid, "LEFT", -2, 0)
	else
		icon:SetPoint("BOTTOM", self.Name, "TOP", 0, 2)
	end
end

local function OnRaidMarkerUpdate(element)
	Module.AnchorSoftIcon(element:GetParent())
end

local function OnUnitTarget(self, _, unit)
	if unit ~= self.unit then
		return
	end
	local cast = self.Castbar
	if cast and cast:IsShown() and not cast.__failed then
		UpdateCastTarget(cast, unit)
		UpdateAimedGlow(cast, unit)
	end
	-- The off-tank color follows who the mob is hitting.
	if self.__repaintOnTarget and self.Health then
		CustomHealthColor(self.Health, unit)
	end
end

-- The events only some options need. Registering one that is already on, or
-- dropping one that is not, does nothing.
local function ConfigureEvents(self, db)
	self.__repaintOnTarget = db.ThreatHealthColor or nil
	local cast = self.Castbar
	if self.__repaintOnTarget or (cast and (cast.TargetText or cast.__aimedOn)) then
		self:RegisterEvent("UNIT_TARGET", OnUnitTarget)
	else
		self:UnregisterEvent("UNIT_TARGET", OnUnitTarget)
	end
	if db.ThreatColor or db.ThreatHealthColor then
		self:RegisterEvent("UNIT_THREAT_LIST_UPDATE", OnThreatChanged)
	else
		self:UnregisterEvent("UNIT_THREAT_LIST_UPDATE", OnThreatChanged)
	end
end

-- The test plates (Preview.lua) are built by this style too.
function Module.Style(self, unit)
	-- The test plates show the player, and oUF's cast bar takes Blizzard's own cast
	-- bars off the screen for a player frame, unless it is marked as a child.
	if not self.isNamePlate then
		self.isChild = true
	end
	-- oUF anchors `self` to the whole nameplate, so it is not sized here. The
	-- health bar carries the visible size, and everything else hangs off it.
	-- Profile.lua times each builder while it runs.
	local run = Module.ProfileRun
	if run then
		run("style: health", BuildHealth, self)
		run("style: name", BuildName, self)
		run("style: castbar", BuildCastbar, self)
		run("style: private auras", BuildPrivateAuras, self)
		run("style: indicators", BuildIndicators, self)
		if Module.BuildExtras then
			run("style: extras", Module.BuildExtras, self)
		end
	else
		BuildHealth(self)
		BuildName(self)
		BuildCastbar(self)
		BuildPrivateAuras(self)
		BuildIndicators(self)
		-- Power bar and minion badge, see Extras.lua.
		if Module.BuildExtras then
			Module.BuildExtras(self)
		end
	end
	-- The debuff and buff rows wait for the first unit that shows them, see
	-- EnsureAuraRows in Auras.lua. The empty tracker list keeps the oUF element
	-- enabled so rows built later still follow the plate's unit.
	self.KKUIAuras = self.KKUIAuras or {}
	if self.isNamePlate then
		self.__aurasPending = true
	elseif run then
		run("style: debuffs", BuildDebuffs, self)
		run("style: enemy buffs", BuildEnemyBuffs, self)
		run("style: crowd control", BuildCrowdControl, self)
	else
		BuildDebuffs(self)
		BuildEnemyBuffs(self)
		BuildCrowdControl(self)
	end

	-- Raid target marker above the name. On the plate, not the health bar, so it
	-- still shows on name-only plates, which hide the health bar.
	local raid = self:CreateTexture(nil, "OVERLAY")
	raid:SetSize(20, 20)
	raid:SetPoint("BOTTOM", self.Name, "TOP", 0, 2)
	raid.PostUpdate = OnRaidMarkerUpdate
	self.RaidTargetIndicator = raid

	-- Unitless events, fired on every plate by oUF, keep the target accent and
	-- the quest marker current without waiting on a health tick.
	self:RegisterEvent("PLAYER_TARGET_CHANGED", OnTargetChanged, true)
	self:RegisterEvent("UPDATE_MOUSEOVER_UNIT", OnMouseover, true)
	self:RegisterEvent("UNIT_FACTION", OnFactionChanged)
	self:RegisterEvent("UNIT_FLAGS", OnFlagsChanged)
	ConfigureEvents(self, C.Nameplate)
	if self.QuestIcon then
		EnsureQuestWatcher()
	end
	if self.ClassIcon then
		self:RegisterEvent("GROUP_ROSTER_UPDATE", OnRosterChanged, true)
		self:RegisterEvent("PLAYER_ROLES_ASSIGNED", OnRosterChanged, true)
	end
end

-- Live options

local function ConfigurePlate(self)
	local db = C.Nameplate
	ConfigureHealth(self, db)
	ConfigureName(self, db)
	ConfigureCastbar(self, db)
	ConfigureIndicators(self, db)
	ConfigureAuraRows(self)
	ConfigurePrivateAuras(self)
	if Module.ConfigureExtras then
		Module.ConfigureExtras(self)
	end
	ConfigureEvents(self, db)
	-- The health pass settles the colors and everything shown or hidden with it.
	-- A pooled plate gets that when it next shows a unit.
	if self.unit and self:IsVisible() and self.Health.ForceUpdate then
		self.Health:ForceUpdate()
		self:UpdateTags()
	end
end

local APPLY_KEY = "Nameplates.Settings"

local function ApplySettingsNow()
	-- The plate size, the aura rows and the test plates cannot be changed in
	-- combat, so the whole pass waits for it to end and stays in one piece.
	if InCombatLockdown() then
		K.DeferCombat(APPLY_KEY, ApplySettingsNow)
		return
	end
	-- Built again from the new range the next time a plate asks for it.
	executeCurve = nil
	Module:ApplyDriverSettings()
	for _, frame in next, oUF.objects do
		-- __previewNameOnly is only set on the test plates, true or false.
		if frame.isNamePlate or frame.__previewNameOnly ~= nil then
			ConfigurePlate(frame)
		end
	end
	if Module.RefreshTargetPower then
		Module:RefreshTargetPower()
	end
	if Module.RefreshPreview then
		Module:RefreshPreview()
	end
end

-- Puts the current options on every plate, the pooled ones included. Plates made
-- later read them as they are built. A slider calls this on every step of a drag,
-- so the calls are merged into one pass.
local APPLY_DELAY = 0.05

function Module:ApplySettings()
	if self.driver then
		K.Coalesce(APPLY_KEY, APPLY_DELAY, ApplySettingsNow)
	end
end
