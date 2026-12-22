--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Indicators.lua
	Purpose:
		The small status icons: raid marker, combat, resting, quest, leader, role,
		ready check, resurrect, summon.

		Every icon sits inside the health bar rather than poking out above it.
		Group frames are laid out by a secure header, so anything that overflowed
		the frame would land on the neighbour above.

		Threat is the exception: instead of yet another icon it recolours the
		health border, which is far easier to read mid pull.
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

-- ---------------------------------------------------------------------------
-- Mouseover and target-select highlight
-- ---------------------------------------------------------------------------

-- Show the select texture while this frame's unit is the current target. Runs
-- for every frame on PLAYER_TARGET_CHANGED, so a party member lighting up the
-- moment you target them is handled without a per-unit event.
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

-- A hover texture shown while the cursor is over the frame, and a select texture
-- shown while the frame's unit is the target. Both sit over the health bar. The
-- element above drives the select texture.
--
-- These were the last two game atlases we leaned on for colour. Their tint was
-- baked into the art, so alone in the whole UI they could not be retuned from the
-- palette. They are a flat additive tint now, accent for the cursor and gold for
-- your target, which is the same language the rest of the UI speaks. Additive
-- keeps them lifting the bar underneath rather than covering it, exactly as the
-- atlas glows did.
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

	-- The target-select glow is only wanted on the group frames, where picking a
	-- member out of the grid matters. Player, target, focus, and boss frames skip
	-- it (you always know what those are), so only the hover glow above applies.
	-- The target lights the health border itself. It is drawn white and added
	-- over the real border, so a dispel or threat colour stays readable and only
	-- gets brighter, where a gold fill tinted the bar and hid the health colour.
	if self.mystyle == "party" or self.mystyle == "raid" then
		self.KKUI_Select = K.CreateHighlightBorder(anchor, 1, 1, 1, 0.9)

		-- Marker so oUF enables the select element (it drives KKUI_Select).
		self.KKUI_SelectHighlight = self.KKUI_SelectHighlight or {}
	end
end

-- Small helper so every icon below is one line.
local function Icon(parent, size, ...)
	local texture = parent:CreateTexture(nil, "OVERLAY")
	texture:SetSize(size, size)
	texture:SetPoint(...)
	return texture
end

-- ---------------------------------------------------------------------------
-- Threat on the health border
-- ---------------------------------------------------------------------------

local function ThreatPostUpdate(element, _, status, color)
	local frame = element.__owner
	-- The threat state can come back secret, which cannot be compared.
	frame.__threatColor = (not IsSecret(status) and status and status > 0) and color or nil
	Module.RefreshHealthBorder(frame)
end

function Build.Threat(self)
	-- Called from Build.Indicators, so a style that also asks for it directly must
	-- not end up with a second orphaned texture on every frame.
	if self.ThreatIndicator then
		return self.ThreatIndicator
	end
	-- oUF wants a widget it can show, hide, and tint. We only care about the
	-- colour it hands to PostUpdate, so the widget itself stays invisible.
	local proxy = self.Health:CreateTexture(nil, "OVERLAY")
	proxy:SetSize(1, 1)
	proxy:SetPoint("CENTER")
	proxy:SetAlpha(0)
	proxy.PostUpdate = ThreatPostUpdate

	self.ThreatIndicator = proxy
	return proxy
end

-- ---------------------------------------------------------------------------
-- Dispellable debuff highlight (party / raid)
-- ---------------------------------------------------------------------------

-- ColorMixins for each dispel type, built once so the border refresh can call
-- color:GetRGB() like it does for threat. Forever has no DebuffTypeColor table,
-- only the per-type DEBUFF_TYPE_<TYPE>_COLOR constants, so those come first and
-- the old table fills anything they leave out.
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

-- Used when the school of a dispellable debuff is hidden or has no colour of its
-- own. The border still lights up, just in a neutral shade.
local UNKNOWN_SCHOOL = CreateColor(1, 1, 1)

-- The client draws the highlight, see K.CreateDispelOverlay. This reads the aura
-- instead only where that is not available, and clears the colour the test mode
-- leaves behind.
-- Colour the health border for the first dispellable debuff on the unit. Aura
-- fields can be secret in Midnight, so the dispel type is only trusted when it
-- reads as a plain string. Implemented as a real oUF element so oUF drives it on
-- UNIT_AURA and, crucially, re-runs it when a header child is handed a new unit
-- (otherwise a recycled raid frame keeps the previous member's border colour).
local function Update(self, event, unit)
	if unit and unit ~= self.unit then
		return
	end
	unit = self.unit
	if not unit then
		return
	end

	-- The RAID flag on a harmful filter keeps only the debuffs the player can remove
	-- right now, spec and talents included, so the first aura it returns is the one
	-- to show and there is nothing to walk.
	local color
	local data = not self.KKUI_DispelOverlay and K.GetAuraData(unit, 1, DISPEL_FILTER)
	if data then
		local dispel = data.dispelName
		if not IsSecret(dispel) and dispel then
			color = DispelColor(dispel)
		end
		color = color or UNKNOWN_SCHOOL
	end

	-- Most aura changes on a raid member leave the colour as it was, so only a
	-- real change, or a forced pass for a frame handed a new unit, repaints.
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

-- The element only needs a truthy table for oUF to enable and drive it, the work
-- happens on the shared health border, so there is no widget to position.
function Build.DispelHighlight(self)
	self.DispelHighlight = {}
	-- The wash RefreshHealthBorder tints. Below the name and the hover and target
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

-- ---------------------------------------------------------------------------
-- Indicator sets
-- ---------------------------------------------------------------------------

-- Everything a unit gets regardless of type. Corners are assigned once, here and
-- in the sets below, so no two icons ever land on the same one:
--   top left     resting, quest, leader, assistant
--   top right    raid marker
--   bottom left  group role
--   bottom right combat, raid role
-- Text always runs down the middle, so it stays clear of all four.
function Build.Indicators(self, size)
	local health = self.Health

	self.RaidTargetIndicator = Icon(health, size or 14, "TOPRIGHT", health, "TOPRIGHT", -1, -1)

	Build.PhaseIndicator(self)
	Build.Threat(self)
end

-- Shows a phase icon when the unit is in a different phase or war-mode shard, so
-- an out-of-phase group member reads clearly. oUF drives its visibility.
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

-- The animated "Zzz" sleep loop Blizzard plays on its player frame, a 7x6, 42
-- frame flipbook driven by Blizzard's own FlipBook animation, so it renders
-- exactly the way the default frame does. We just wear it in the portrait corner
-- and only run the loop while it is actually shown (resting).
local REST_ATLAS = "UI-HUD-UnitFrame-Player-Rest-Flipbook"

local function BuildRestingFlipbook(self, anchor, size)
	local rest = CreateFrame("Frame", nil, self)
	rest:SetSize(size, size)
	-- Sit on the top-left corner of the portrait.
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

	-- Only run the loop while resting, so a hidden icon is not animating for
	-- nothing. oUF shows/hides the element, we just start and stop the loop.
	rest.PostUpdate = function(element, isResting)
		if isResting then
			element.Anim:Play()
		else
			element.Anim:Stop()
		end
	end

	return rest
end

-- Player only. Combat and resting flags.
function Build.PlayerIndicators(self)
	local health = self.Health

	self.CombatIndicator = Icon(health, 20, "LEFT", health, "LEFT", 4, 0)
	-- Prefer the portrait corner, falling back to the health bar if the frame has
	-- no portrait.
	self.RestingIndicator = BuildRestingFlipbook(self, self.Portrait or health, 22)
end

-- Player, target and focus. The leader crown on the portrait's lower outer
-- corner, since the corners of the health bar are taken. Your own frame also shows
-- the ready check answer and, in a raid, the number of your group.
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

-- Target and focus. The quest badge, so quest mobs stand out at a glance.
function Build.QuestIndicator(self)
	self.QuestIndicator = Icon(self.Health, 14, "TOPLEFT", self.Health, "TOPLEFT", 1, -1)
end

-- ---------------------------------------------------------------------------
-- Quest helper objective icon
-- ---------------------------------------------------------------------------
-- The quest helper puts its objective icon (loot, slay, talk) on Blizzard's
-- target frame, which ours replaces, so it ended up on a hidden frame. This shows
-- the same icon beside our target. oUF refreshes every element of the target
-- frame on a target change, so only quest progress needs its own events. It sits
-- outside the health bar's left edge, which is free on the mirrored target layout.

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

-- Party and raid. Everything a healer needs to see on a roster.
function Build.GroupIndicators(self, cfg)
	local health = self.Health

	-- Leader and assistant share a corner. Only one can ever be shown.
	self.LeaderIndicator = Icon(health, 12, "TOPLEFT", health, "TOPLEFT", 1, -1)
	self.AssistantIndicator = Icon(health, 12, "TOPLEFT", health, "TOPLEFT", 1, -1)

	-- Clean role glyphs from the modern icon set. Only tank and healer are worth
	-- showing, a DPS icon on every damage dealer is pure noise, so that role gets a
	-- blank atlas.
	--
	-- The role is chosen by the game's own unit frame helper, which stays correct
	-- when a unit's role is hidden from addons, and it is told which art to use
	-- per role.
	if not cfg or cfg.RoleIcon ~= false then
		self.GroupRoleIndicator = Icon(health, 12, "BOTTOMLEFT", health, "BOTTOMLEFT", 1, 1)
		self.GroupRoleIndicator.tankAtlas = "icons_16x16_tank"
		self.GroupRoleIndicator.healerAtlas = "icons_16x16_heal"
		self.GroupRoleIndicator.damageAtlas = ""
	end
	self.RaidRoleIndicator = Icon(health, 11, "BOTTOMRIGHT", health, "BOTTOMRIGHT", -1, 1)

	-- Transient overlays. They only appear for a few seconds at a time, so they
	-- are allowed to sit right over the middle of the bar.
	self.ReadyCheckIndicator = Icon(health, 16, "CENTER", health, "CENTER", 0, 0)
	self.ResurrectIndicator = Icon(health, 18, "CENTER", health, "CENTER", 0, 0)
	self.SummonIndicator = Icon(health, 18, "CENTER", health, "CENTER", 0, 0)

	-- Fade members who are out of range so they read as unreachable.
	Build.Range(self)
end
