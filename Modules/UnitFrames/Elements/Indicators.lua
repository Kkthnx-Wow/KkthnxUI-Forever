--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Indicators.lua
	Purpose:
		The small status icons: raid marker, combat, resting, quest, leader, role,
		ready check, resurrect, summon. Threat and dispellable debuffs color the
		health border instead.

		Icons stay inside the health bar on group frames. A secure header stacks
		those, so anything past the frame would land on the neighbor above.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build
local oUF = K.oUF

local IsSecret = K.IsSecret

local CreateColor = CreateColor
local DebuffTypeColor = DebuffTypeColor
local UnitExists = UnitExists
local UnitIsUnit = UnitIsUnit

-- Hover and target highlight

-- Runs for every frame on PLAYER_TARGET_CHANGED, so no per-unit event is
-- needed.
local function SelectUpdate(self)
	local highlight = self.KKUI_Select
	if not highlight then
		return
	end
	local unit = self.unit
	local isTarget = unit and UnitExists(unit) and UnitIsUnit(unit, "target")
	highlight:SetShown(not IsSecret(isTarget) and isTarget and true or false)
end

local function SelectForceUpdate(element)
	return SelectUpdate(element.__owner)
end

local function SelectEnable(self)
	if self.KKUI_SelectHighlight then
		self.KKUI_SelectHighlight.__owner = self
		self.KKUI_SelectHighlight.ForceUpdate = SelectForceUpdate
		self:RegisterEvent("PLAYER_TARGET_CHANGED", SelectUpdate, true)
		return true
	end
end

local function SelectDisable(self)
	if self.KKUI_SelectHighlight then
		self:UnregisterEvent("PLAYER_TARGET_CHANGED", SelectUpdate)
	end
end

oUF:AddElement("KKUI_SelectHighlight", SelectUpdate, SelectEnable, SelectDisable)

-- A flat additive tint, which lifts the bar underneath and does not cover it.
local function TintOverlay(anchor, sublevel, color, alpha)
	local tex = anchor:CreateTexture(nil, "OVERLAY", nil, sublevel)
	tex:SetPoint("TOPLEFT", anchor, "TOPLEFT", -1, 1)
	tex:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", 1, -1)
	tex:SetColorTexture(color[1], color[2], color[3], alpha)
	tex:SetBlendMode("ADD")
	tex:Hide()
	return tex
end

function Build.Highlight(self)
	local anchor = self.Health or self

	local hover = TintOverlay(anchor, 6, K.Colors.accent, K.GradientAlpha.hover)
	self.KKUI_Hover = hover
	self:HookScript("OnEnter", function()
		hover:Show()
	end)
	self:HookScript("OnLeave", function()
		hover:Hide()
	end)

	-- Only group frames mark the target, where picking a member out of the grid
	-- matters. White added over the real border keeps a dispel or threat color
	-- readable, and leaves the health color alone.
	if self.mystyle == "party" or self.mystyle == "raid" then
		self.KKUI_Select = K.CreateHighlightBorder(anchor, 1, 1, 1, 0.9)

		-- Marker so oUF enables the select element, which drives KKUI_Select.
		self.KKUI_SelectHighlight = self.KKUI_SelectHighlight or {}
	end
end

local function Icon(parent, size, ...)
	local texture = parent:CreateTexture(nil, "OVERLAY")
	texture:SetSize(size, size)
	texture:SetPoint(...)
	return texture
end

-- Threat

local function ThreatPostUpdate(element, _, status, color)
	local frame = element.__owner
	-- The threat state can come back secret, which cannot be compared.
	frame.__threatColor = (not IsSecret(status) and status and status > 0) and color or nil
	Module.RefreshHealthBorder(frame)
end

function Build.Threat(self)
	-- A style may also call this directly, and must not end up with a second
	-- texture.
	if self.ThreatIndicator then
		return self.ThreatIndicator
	end
	-- oUF wants a widget to show, hide and tint. Only the color it hands to
	-- PostUpdate matters, so the widget stays invisible.
	local proxy = self.Health:CreateTexture(nil, "OVERLAY")
	proxy:SetSize(1, 1)
	proxy:SetPoint("CENTER")
	proxy:SetAlpha(0)
	proxy.PostUpdate = ThreatPostUpdate

	self.ThreatIndicator = proxy
	return proxy
end

-- Dispellable debuffs

-- Built once, as objects with the GetRGB the border refresh calls. Forever has
-- no DebuffTypeColor table, only the DEBUFF_TYPE_<TYPE>_COLOR constants, so
-- those come first and the old table fills anything they leave out.
local DISPEL_TYPES = { Magic = "MAGIC", Curse = "CURSE", Disease = "DISEASE", Poison = "POISON", Bleed = "BLEED" }

local dispelColors
local function DispelColor(name)
	if not dispelColors then
		dispelColors = {}
		for kind, key in pairs(DISPEL_TYPES) do
			local c = _G["DEBUFF_TYPE_" .. key .. "_COLOR"]
			if type(c) == "table" and c.GetRGB then
				dispelColors[kind] = CreateColor(c:GetRGB())
			end
		end
		for kind, c in pairs(DebuffTypeColor or {}) do
			if not dispelColors[kind] and type(c) == "table" and c.r then
				dispelColors[kind] = CreateColor(c.r, c.g, c.b)
			end
		end
	end
	return name and dispelColors[name]
end

local DISPEL_FILTER = "HARMFUL|RAID"

-- For a dispellable debuff whose school is hidden or has no color of its own.
local UNKNOWN_SCHOOL = CreateColor(1, 1, 1)

-- The client draws the highlight (K.CreateDispelOverlay). This reads the aura
-- only where that is not available, and clears the color test mode leaves
-- behind. As an oUF element it runs again when a header child gets a new unit,
-- or a recycled raid frame would keep the last member's color.
local function Update(self, event, unit)
	if unit and unit ~= self.unit then
		return
	end
	unit = self.unit
	if not unit then
		return
	end

	-- The RAID flag on a harmful filter keeps only the debuffs the player can
	-- remove right now, spec and talents included, so the first aura is the one to
	-- show.
	local color
	local data = not self.KKUI_DispelOverlay and K.GetAuraData(unit, 1, DISPEL_FILTER)
	if data then
		local dispel = data.dispelName
		if not IsSecret(dispel) and dispel then
			color = DispelColor(dispel)
		end
		color = color or UNKNOWN_SCHOOL
	end

	-- Most aura changes on a raid member leave the color as it was, so only a real
	-- change, or a forced pass for a new unit, repaints.
	if color == self.__dispelColor and event == "UNIT_AURA" then
		return
	end
	self.__dispelColor = color
	Module.RefreshHealthBorder(self)
end

local function Path(self, ...)
	return (self.DispelHighlight.Override or Update)(self, ...)
end

local function ForceUpdate(element)
	return Path(element.__owner, "ForceUpdate", element.__owner.unit)
end

local function Enable(self)
	local element = self.DispelHighlight
	if element then
		element.__owner = self
		element.ForceUpdate = ForceUpdate
		if not self.KKUI_DispelOverlay then
			self:RegisterEvent("UNIT_AURA", Path)
		end
		return true
	end
end

local function Disable(self)
	local element = self.DispelHighlight
	if element then
		self:UnregisterEvent("UNIT_AURA", Path)
		self.__dispelColor = nil
		Module.RefreshHealthBorder(self)
	end
end

oUF:AddElement("DispelHighlight", Path, Enable, Disable)

-- oUF only needs a truthy table to enable the element. The shared health border
-- does the drawing.
function Build.DispelHighlight(self)
	self.DispelHighlight = {}
	-- RefreshHealthBorder tints the wash. Below the name and the hover and target
	-- tints, over the health fill.
	local health = self.Health
	if health then
		local wash = health:CreateTexture(nil, "OVERLAY", nil, -2)
		wash:SetAllPoints(health)
		wash:SetColorTexture(1, 1, 1, 1)
		wash:Hide()
		self.KKUI_DispelWash = wash

		local overlay = K.CreateDispelOverlay(self, health)
		self.KKUI_DispelOverlay = overlay
		K.TrackAuraContainer(self, overlay)
	end
end

-- Indicator sets

-- Corners are assigned once, here and in the sets below, so no two icons land
-- on the same one:
--   top left     resting, quest, leader, assistant
--   top right    raid marker
--   bottom left  group role
--   bottom right combat, raid role
-- Text runs down the middle, clear of all four.
function Build.Indicators(self, size)
	local health = self.Health

	self.RaidTargetIndicator = Icon(health, size or 14, "TOPRIGHT", health, "TOPRIGHT", -1, -1)

	Build.PhaseIndicator(self)
	Build.Threat(self)
end

-- Shown for a unit in a different phase or war-mode shard. oUF drives its
-- visibility.
function Build.PhaseIndicator(self)
	local frame = CreateFrame("Frame", nil, self.Health)
	frame:SetSize(18, 18)
	frame:SetPoint("CENTER", self.Health, "CENTER", 0, 0)
	local icon = frame:CreateTexture(nil, "OVERLAY")
	icon:SetAllPoints()
	frame.Icon = icon
	self.PhaseIndicator = frame
	return frame
end

-- The "Zzz" loop of Blizzard's player frame, a flipbook of 7 rows and 6
-- columns.
local REST_ATLAS = "UI-HUD-UnitFrame-Player-Rest-Flipbook"

local function BuildRestingFlipbook(self, anchor, size)
	local rest = CreateFrame("Frame", nil, self)
	rest:SetSize(size, size)
	rest:SetPoint("CENTER", anchor, "TOPLEFT", 3, -3)
	rest:SetFrameLevel(self:GetFrameLevel() + 6)

	local tex = rest:CreateTexture(nil, "OVERLAY")
	tex:SetAllPoints()
	tex:SetAtlas(REST_ATLAS)

	local group = rest:CreateAnimationGroup()
	group:SetLooping("REPEAT")
	local flip = group:CreateAnimation("FlipBook")
	flip:SetTarget(tex)
	flip:SetDuration(1.5)
	flip:SetFlipBookRows(7)
	flip:SetFlipBookColumns(6)
	flip:SetFlipBookFrames(42)
	flip:SetFlipBookFrameWidth(0) -- 0 lets the flipbook derive the frame size
	flip:SetFlipBookFrameHeight(0)
	flip:SetSmoothing("NONE")
	rest.Anim = group

	-- A hidden icon must not animate. oUF shows and hides the element.
	rest.PostUpdate = function(element, isResting)
		if isResting then
			element.Anim:Play()
		else
			element.Anim:Stop()
		end
	end

	return rest
end

function Build.PlayerIndicators(self)
	local health = self.Health

	self.CombatIndicator = Icon(health, 20, "LEFT", health, "LEFT", 4, 0)
	self.RestingIndicator = BuildRestingFlipbook(self, self.Portrait or health, 22)
end

-- The leader crown sits on the portrait's lower outer corner, since the corners
-- of the health bar are taken. Your own frame also shows the ready check answer
-- and, in a raid, the number of your group.
function Build.GroupStatus(self, side)
	local health = self.Health
	-- A frame of its own, above the portrait model.
	local holder = CreateFrame("Frame", nil, self)
	holder:SetSize(14, 14)
	holder:SetFrameLevel(self:GetFrameLevel() + 6)
	local x = side == "left" and 3 or -3
	holder:SetPoint("CENTER", self.Portrait or health, side == "left" and "BOTTOMLEFT" or "BOTTOMRIGHT", x, 3)
	self.LeaderIndicator = Icon(holder, 14, "CENTER", holder, "CENTER", 0, 0)

	if self.mystyle ~= "player" then
		return
	end
	self.ReadyCheckIndicator = Icon(health, 20, "CENTER", health, "CENTER", 0, 0)
	local group = Module.NewText(health, 9)
	group:SetPoint("BOTTOMRIGHT", health, "BOTTOMRIGHT", -3, 2)
	group:SetJustifyH("RIGHT")
	self:Tag(group, "[kkui:raidgroup]")
	self.KKUI_RaidGroup = group
end

function Build.QuestIndicator(self)
	self.QuestIndicator = Icon(self.Health, 14, "TOPLEFT", self.Health, "TOPLEFT", 1, -1)
end

-- Questie objective icon

-- Questie puts its objective icon (loot, slay, talk) on Blizzard's target
-- frame, which ours hides, so the icon is shown here instead. oUF refreshes it
-- on a target change, so only quest progress needs events.

local function QuestieIconUpdate(self)
	local element = self.KKUI_QuestieIcon
	if not element then
		return
	end
	local texture = K.Questie.UnitIcon(self.unit)
	if texture then
		element:SetTexture(texture)
		element:Show()
	else
		element:Hide()
	end
end

local function QuestieIconForceUpdate(element)
	return QuestieIconUpdate(element.__owner)
end

local function QuestieIconEnable(self)
	local element = self.KKUI_QuestieIcon
	if not element then
		return
	end
	element.__owner = self
	element.ForceUpdate = QuestieIconForceUpdate
	self:RegisterEvent("QUEST_LOG_UPDATE", QuestieIconUpdate, true)
	-- The bridge keeps its listeners for the session, so each frame joins once.
	if not element.__listening then
		element.__listening = true
		K.Questie.OnUpdate(function()
			if element.__owner:IsShown() then
				QuestieIconUpdate(element.__owner)
			end
		end)
	end
	return true
end

local function QuestieIconDisable(self)
	local element = self.KKUI_QuestieIcon
	if element then
		element:Hide()
		self:UnregisterEvent("QUEST_LOG_UPDATE", QuestieIconUpdate)
	end
end

oUF:AddElement("KKUI_QuestieIcon", QuestieIconUpdate, QuestieIconEnable, QuestieIconDisable)

function Build.QuestieIcon(self)
	local icon = Icon(self.Health, 20, "RIGHT", self.Health, "LEFT", -4, 0)
	icon:Hide()
	self.KKUI_QuestieIcon = icon
end

function Build.GroupIndicators(self, cfg)
	local health = self.Health

	-- They share a corner, as only one can ever be shown.
	self.LeaderIndicator = Icon(health, 12, "TOPLEFT", health, "TOPLEFT", 1, -1)
	self.AssistantIndicator = Icon(health, 12, "TOPLEFT", health, "TOPLEFT", 1, -1)

	-- The game's own unit frame helper picks the role, which stays correct when a
	-- role is hidden from addons. Damage dealers get a blank atlas, as an icon on
	-- each is noise.
	if not cfg or cfg.RoleIcon ~= false then
		self.GroupRoleIndicator = Icon(health, 12, "BOTTOMLEFT", health, "BOTTOMLEFT", 1, 1)
		self.GroupRoleIndicator.tankAtlas = "icons_16x16_tank"
		self.GroupRoleIndicator.healerAtlas = "icons_16x16_heal"
		self.GroupRoleIndicator.damageAtlas = ""
	end
	self.RaidRoleIndicator = Icon(health, 11, "BOTTOMRIGHT", health, "BOTTOMRIGHT", -1, 1)

	-- These only appear for a few seconds, so they may cover the middle of the
	-- bar.
	self.ReadyCheckIndicator = Icon(health, 16, "CENTER", health, "CENTER", 0, 0)
	self.ResurrectIndicator = Icon(health, 18, "CENTER", health, "CENTER", 0, 0)
	self.SummonIndicator = Icon(health, 18, "CENTER", health, "CENTER", 0, 0)

	Build.Range(self)
end
