--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Bars.lua
	Purpose:
		The bars: health with heal prediction and absorbs, power with the cast cost,
		additional power, and the alternative power of boss encounters.

		Health and power are separate boxes, each with its own background and border.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateColor = CreateColor
local CreateFrame = CreateFrame
local IsSecret = K.IsSecret
local UnitClass = UnitClass
local UnitIsPlayer = UnitIsPlayer
local UnitInPartyIsAI = UnitInPartyIsAI
local UnitReaction = UnitReaction
local ipairs = ipairs
local UnitCanAttack = UnitCanAttack
local UnitIsTapDenied = UnitIsTapDenied
local UnitPlayerControlled = UnitPlayerControlled
local UnitPowerType = UnitPowerType
local UnitThreatSituation = UnitThreatSituation
local oUF = K.oUF

-- The only interpolation the client offers besides Immediate.
local function Smoothing()
	if C.Unitframe.Smooth then
		return Enum.StatusBarInterpolation.ExponentialEaseOut
	end
	return Enum.StatusBarInterpolation.Immediate
end

local SMOOTH_BARS = { "Health", "Power", "AdditionalPower" }

-- The empty part of the bar shows the gradient, as in the rest of the UI.
local function CreateBox(parent, height)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetStatusBarTexture(Module.Texture())
	if height then
		bar:SetHeight(height)
	end
	K.CreateGradientBackground(bar, 0.9)
	K.CreateBorder(bar)
	return bar
end

-- Bar shading

-- The empty part of the bar takes a dark version of the fill color, so an
-- almost dead target still reads as its class.
local BACKDROP_TINT = 0.22
-- Matches the flat backdrop underneath, so the tint does not make a bar
-- suddenly opaque.
local BACKDROP_ALPHA = 0.9

-- sublevel defaults under the bar's own gradient background, so the shade only
-- deepens it. The Dark mode passes one above it, as its color has to show.
local function AddBackdropTint(bar, sublevel)
	local tint = bar:CreateTexture(nil, "BACKGROUND", nil, sublevel or -6)
	K.SetTextureAsset(tint, Module.Texture())
	tint:SetAllPoints()
	tint:SetVertexColor(0.2, 0.2, 0.2, BACKDROP_ALPHA)
	K.DisablePixelSnap(tint)
	bar.KKUI_Tint = tint
	return tint
end

-- The color is read back off the widget, as the ColorMixin argument is nil for
-- the power element's atlas and alternative color paths.
local function ShadeBar(bar)
	if not bar.KKUI_Tint then
		return
	end
	local texture = bar:GetStatusBarTexture()
	-- Blizzard's power atlases carry their color in the art. Our atlas bar texture
	-- is gray and colored like a file, so it is shaded as normal.
	local atlas = texture:GetAtlas()
	if atlas and not K.StatusbarAtlases[atlas] then
		return
	end

	local r, g, b = texture:GetVertexColor()
	-- A smooth health curve hands back a secret color, which cannot be multiplied.
	if IsSecret(r) or not r then
		return
	end
	bar.KKUI_Tint:SetVertexColor(r * BACKDROP_TINT, g * BACKDROP_TINT, b * BACKDROP_TINT, BACKDROP_ALPHA)
end

-- Returns whether the bar needs shading on every color update, so the caller
-- can skip the hook when it is off.
local function AddShading(bar)
	if C.Unitframe.BarBackdrop then
		AddBackdropTint(bar)
		return true
	end
	return false
end

-- The Dark health color: a charcoal fill over a light gray backdrop, both
-- neutral, so a badly hurt unit never shows a bright bar that reads as full.
-- The power bar carries the unit's color instead.
local DARK_FILL = 0.25
local DARK_BACKDROP = 0.6

local function DarkenBar(bar)
	bar:SetStatusBarColor(DARK_FILL, DARK_FILL, DARK_FILL)
end

-- Last step of every health color update, and of the config mode samples.
local function FinishHealthColor(bar)
	if bar.__dark then
		DarkenBar(bar)
	elseif bar.__shaded then
		ShadeBar(bar)
	end
end
Module.FinishHealthColor = FinishHealthColor

-- Health

-- Drawn as on the game's own frames: your heals, then everyone else's, then
-- shields run right from the health edge, and heal absorbs eat back left into
-- the health. oUF sizes the bars and sets their values.
local PREDICTION_ALPHA = {
	healingPlayer = 0.55,
	healingOther = 0.3,
	damageAbsorb = 0.4,
	healAbsorb = 0.5,
}
-- Slivers that mark a shield or heal absorb too big to show.
local OVER_INDICATOR_WIDTH = 3

local function CreatePredictionBar(parent, color, alpha, reverse)
	local bar = CreateFrame("StatusBar", nil, parent)
	bar:SetStatusBarTexture(Module.Texture())
	bar:SetStatusBarColor(color[1], color[2], color[3], alpha)
	bar:SetPoint("TOP")
	bar:SetPoint("BOTTOM")
	bar:SetReverseFill(reverse or false)
	return bar
end

local function CreateOverIndicator(parent, color, side)
	local sliver = parent:CreateTexture(nil, "OVERLAY")
	sliver:SetColorTexture(color[1], color[2], color[3], 1)
	sliver:SetBlendMode("ADD")
	sliver:SetPoint("TOP" .. side)
	sliver:SetPoint("BOTTOM" .. side)
	sliver:SetWidth(OVER_INDICATOR_WIDTH)
	return sliver
end

local function AddPrediction(health)
	local colors = K.Colors

	-- The calculator's own limits hold every value inside the bar: heals stop at
	-- full health, shields fill what health and heals leave missing, and a heal
	-- absorb stops at the left edge.
	local clamp = Enum and Enum.UnitDamageAbsorbClampMode
	if clamp then
		health.damageAbsorbClampMode = clamp.MissingHealth
		health.healAbsorbClampMode = Enum.UnitHealAbsorbClampMode.CurrentHealth
		health.incomingHealClampMode = Enum.UnitIncomingHealClampMode.MissingHealth
		health.healAbsorbMode = Enum.UnitHealAbsorbMode.ReducedByIncomingHeals
	end
	health.incomingHealOverflow = 1

	-- With smooth bars the health edge glides to a new value while the prediction
	-- is already sized for it, so its pieces could reach past the end for a
	-- moment. A clipping layer keeps them inside.
	local clip = CreateFrame("Frame", nil, health)
	clip:SetAllPoints(health)
	clip:SetClipsChildren(true)
	clip:SetFrameLevel(health:GetFrameLevel() + 1)

	local fill = health:GetStatusBarTexture()

	local healingPlayer = CreatePredictionBar(clip, colors.positive, PREDICTION_ALPHA.healingPlayer)
	healingPlayer:SetPoint("LEFT", fill, "RIGHT", 0, 0)
	health.HealingPlayer = healingPlayer

	local healingOther = CreatePredictionBar(clip, colors.positive, PREDICTION_ALPHA.healingOther)
	healingOther:SetPoint("LEFT", healingPlayer:GetStatusBarTexture(), "RIGHT", 0, 0)
	health.HealingOther = healingOther

	local damageAbsorb = CreatePredictionBar(clip, colors.info, PREDICTION_ALPHA.damageAbsorb)
	damageAbsorb:SetPoint("LEFT", healingOther:GetStatusBarTexture(), "RIGHT", 0, 0)
	health.DamageAbsorb = damageAbsorb

	local healAbsorb = CreatePredictionBar(clip, colors.negative, PREDICTION_ALPHA.healAbsorb, true)
	healAbsorb:SetPoint("RIGHT", fill, "RIGHT", 0, 0)
	health.HealAbsorb = healAbsorb

	-- A shield bigger than the missing health lights the right edge, a heal absorb
	-- bigger than current health lights the left.
	health.OverDamageAbsorbIndicator = CreateOverIndicator(clip, colors.info, "RIGHT")
	health.OverHealAbsorbIndicator = CreateOverIndicator(clip, colors.negative, "LEFT")
end

-- Health border color

-- Dispel, threat and the class color option all want the health border. Each
-- sets a field and calls Module.RefreshHealthBorder, which decides.
local function UnitBorderColor(frame, unit)
	local colors = frame.colors

	-- Either call can hand back a secret boolean, which cannot be tested. That
	-- counts as an unknown unit, with the plain border color.
	local isPlayer = UnitIsPlayer(unit)
	local isAI = UnitInPartyIsAI(unit)
	if IsSecret(isPlayer) or IsSecret(isAI) then
		return nil
	end
	if isPlayer or isAI then
		-- The class token can be secret on restricted units (target of target, some
		-- delve mobs), and a secret can never be a table key. The client's lookup
		-- accepts one and hands back values safe to feed a setter.
		local _, class = UnitClass(unit)
		if IsSecret(class) then
			return C_ClassColor and C_ClassColor.GetClassColor(class)
		elseif class then
			return colors.class[class]
		end
		return nil
	end

	local reaction = K.UnitReactionIndex(unit)
	if reaction then
		return colors.reaction[reaction]
	end
	return nil
end

-- A dispellable debuff also washes the health bar in its school color, rising
-- from the bottom, so it reads from across the grid.
local function RefreshDispelWash(self)
	local wash = self.KKUI_DispelWash
	if not wash then
		return
	end
	local color = self.__dispelColor
	if wash.__kkuiColor == color then
		return
	end
	wash.__kkuiColor = color
	if color then
		local r, g, b = color:GetRGB()
		wash:SetGradient("VERTICAL", CreateColor(r, g, b, 0.65), CreateColor(r, g, b, 0))
		wash:Show()
	else
		wash:Hide()
	end
end

function Module.RefreshHealthBorder(self)
	RefreshDispelWash(self)
	local health = self.Health
	local border = health and health.KKUI_Border
	if not border then
		return
	end

	-- Dispel wins over threat, and threat over the class colored border.
	local color = self.__dispelColor or self.__threatColor
	if not color and C.Unitframe.ClassColorBorder then
		color = self.__unitColor
	end

	-- This runs on every health tick and the answer rarely changes. The colors are
	-- shared objects, so the same one means nothing to repaint. false marks the
	-- plain border, which a theme change repaints on its own.
	local applied = color or false
	if border.__kkuiHealthColor == applied then
		return
	end
	border.__kkuiHealthColor = applied

	if color then
		K.SetBorderColor(border, color:GetRGB())
	else
		K.ResetBorderColor(border)
	end
end

-- Runs after oUF's own coloring. Players and tapped mobs keep oUF's color.
-- Enemies get a threat color when that option is on, and in the Class mode NPCs
-- take the game's selection color.
local function ColorNPCFill(element, unit)
	local isPlayer = UnitIsPlayer(unit)
	if IsSecret(isPlayer) or isPlayer then
		return
	end

	local controlled = UnitPlayerControlled(unit)
	if not IsSecret(controlled) and not controlled then
		local tapDenied = UnitIsTapDenied(unit)
		if IsSecret(tapDenied) or tapDenied then
			return
		end
	end

	local canAttack = UnitCanAttack("player", unit)
	local attackable = not IsSecret(canAttack) and canAttack

	if attackable and C.Unitframe.ThreatHealthColor then
		local status = UnitThreatSituation("player", unit)
		if not IsSecret(status) and status then
			local color = K.ThreatFillColor(status, K.PlayerIsTank())
			if color then
				element:SetStatusBarColor(color[1], color[2], color[3])
				return
			end
		end
	end

	local mode = C.Unitframe.HealthColor
	if mode == "Class" then
		local index = K.UnitReactionIndex(unit)
		local color = index and oUF.colors.reaction[index]
		if color then
			element:SetStatusBarColor(color:GetRGB())
			return
		end
	end

	-- The gradient already says how hurt a mob is, so it keeps its color.
	if not attackable or mode == "Gradient" then
		return
	end

	-- A readable reaction means oUF's color stands. A secret one would leave the
	-- plain green fill on something we may be fighting, so it takes the hostile
	-- color.
	local reaction = UnitReaction(unit, "player")
	if not IsSecret(reaction) and reaction then
		return
	end
	local hostile = oUF and oUF.colors and oUF.colors.reaction and oUF.colors.reaction[2]
	if hostile then
		element:SetStatusBarColor(hostile:GetRGB())
	end
end

-- Your pet takes its owner's class color. oUF's class pet option asks the
-- client for the pet's class, and a pet reports a fixed one (the warrior
-- token), which would draw it in warrior tan.
local function ColorOwnPet(element, unit)
	if unit ~= "pet" or not element.colorOwnerClass then
		return false
	end
	local color = element.__owner.colors.class[K.Class]
	if not color then
		return false
	end
	element:SetStatusBarColor(color:GetRGB())
	return true
end

local function OnHealthColor(element, unit)
	local frame = element.__owner
	local petColored = ColorOwnPet(element, unit)
	-- Only the class colored border reads it, and this runs on every health event.
	if C.Unitframe.ClassColorBorder then
		frame.__unitColor = petColored and frame.colors.class[K.Class] or UnitBorderColor(frame, unit)
	else
		frame.__unitColor = nil
	end
	Module.RefreshHealthBorder(frame)

	if not petColored then
		ColorNPCFill(element, unit)
	end

	-- After the fill override, so the tint reads the color the bar ends up with.
	FinishHealthColor(element)
end

-- Config mode recolors bars by hand, so it needs the same backdrop shading.
Module.ShadeBar = ShadeBar

local function ThreatChanged(frame, _, unit)
	if unit == frame.unit and frame.Health then
		frame.Health:ForceUpdate()
	end
end

-- The bar settings that change without a reload. oUF only recolors on health,
-- faction and connection events, so a mob at full health that changes aggro
-- would keep its old color without the threat event.
function Module.ConfigureBars(self)
	local smoothing = Smoothing()
	for _, key in ipairs(SMOOTH_BARS) do
		local bar = self[key]
		if bar then
			bar.smoothing = smoothing
		end
	end
	local watch = C.Unitframe.ThreatHealthColor and true or false
	if watch ~= (self.__threatWatched or false) then
		self.__threatWatched = watch
		if watch then
			self:RegisterEvent("UNIT_THREAT_LIST_UPDATE", ThreatChanged)
		else
			self:UnregisterEvent("UNIT_THREAT_LIST_UPDATE", ThreatChanged)
		end
	end
end

function Build.Health(self, height)
	local health = CreateBox(self, height)
	health:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
	health:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, 0)
	health.smoothing = Smoothing()
	local mode = C.Unitframe.HealthColor
	if mode == "Dark" then
		-- Above the bar's gradient background, so the gray reads true.
		local tint = AddBackdropTint(health, 1)
		tint:SetVertexColor(DARK_BACKDROP, DARK_BACKDROP, DARK_BACKDROP, BACKDROP_ALPHA)
		health.__dark = true
	else
		health.__shaded = AddShading(health)
	end
	health.PostUpdateColor = OnHealthColor

	health.colorDisconnected = true
	health.colorTapping = true
	if mode == "Class" then
		health.colorClass = true
		health.colorOwnerClass = true
		health.colorReaction = true
	elseif mode == "Gradient" then
		health.colorSmooth = true
	end
	-- Last link in oUF's color chain. Without it a unit that matches none of the
	-- above keeps the color the bar had last, which the shading would read back
	-- and reuse.
	health.colorHealth = true

	if C.Unitframe.HealthPrediction then
		AddPrediction(health)
	end

	self.Health = health

	Module.ConfigureBars(self)

	if Build.Highlight then
		Build.Highlight(self)
	end

	return health
end

-- Power

-- The power bar in the Dark health mode. A unit with no class or readable
-- reaction keeps its power color, so the bar never holds a stale one from the
-- unit it showed before.
local function OnDarkPowerColor(element, unit, color)
	if not ColorOwnPet(element, unit) and not color then
		local _, token = UnitPowerType(unit)
		local powers = element.__owner.colors.power
		local fallback = (not IsSecret(token) and token and powers[token]) or powers.MANA
		if fallback then
			element:SetStatusBarColor(fallback:GetRGB())
		end
	end
	if element.__shaded then
		ShadeBar(element)
	end
end

-- gap lets the raid frames sit the power bar tight under health. pinBottom
-- anchors the bar to the frame's bottom edge, so the caller can let health fill
-- the space above when power is hidden.
function Build.Power(self, height, gap, pinBottom)
	if not height or height <= 0 then
		return
	end

	gap = gap or Module.GAP
	local power = CreateBox(self, height)
	if pinBottom then
		power:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 0, 0)
		power:SetPoint("BOTTOMRIGHT", self, "BOTTOMRIGHT", 0, 0)
	else
		power:SetPoint("TOPLEFT", self.Health, "BOTTOMLEFT", 0, -gap)
		power:SetPoint("TOPRIGHT", self.Health, "BOTTOMRIGHT", 0, -gap)
	end
	power.smoothing = Smoothing()
	power.frequentUpdates = true

	local shaded = AddShading(power)
	if C.Unitframe.HealthColor == "Dark" then
		-- The dark health bar gives up the unit's color, so the power bar carries it:
		-- class for players, reaction for NPCs.
		power.colorDisconnected = true
		power.colorTapping = true
		power.colorClass = true
		power.colorOwnerClass = true
		power.colorReaction = true
		power.__shaded = shaded
		power.PostUpdateColor = OnDarkPowerColor
	else
		power.colorPower = true
		if shaded then
			power.PostUpdateColor = ShadeBar
		end
	end

	self.Power = power
	return power
end

-- The part of the power bar the running cast will spend, marked back from the
-- power edge as on the game's own player frame. oUF reads the cost and sizes
-- the bar. The body text color reads on any power color.
local COST_ALPHA = 0.35

function Build.CostPrediction(self)
	local power = self.Power
	if not power then
		return
	end

	local clip = CreateFrame("Frame", nil, power)
	clip:SetAllPoints(power)
	clip:SetClipsChildren(true)
	clip:SetFrameLevel(power:GetFrameLevel() + 1)

	local text = K.Colors.text
	local cost = CreateFrame("StatusBar", nil, clip)
	cost:SetStatusBarTexture(Module.Texture())
	cost:SetStatusBarColor(text[1], text[2], text[3], COST_ALPHA)
	cost:SetReverseFill(true)
	cost:SetPoint("TOP")
	cost:SetPoint("BOTTOM")
	cost:SetPoint("RIGHT", power:GetStatusBarTexture(), "RIGHT", 0, 0)

	power.CostPrediction = cost
	return cost
end

-- Druid mana while shifted. Over the bottom of the health bar, so the frame
-- height stays the same in every form.
function Build.AdditionalPower(self)
	local bar = CreateFrame("StatusBar", nil, self.Health)
	bar:SetStatusBarTexture(Module.Texture())
	bar:SetHeight(4)
	bar:SetFrameLevel(self.Health:GetFrameLevel() + 3)
	bar:SetPoint("BOTTOMLEFT", self.Health, "BOTTOMLEFT", 0, 0)
	bar:SetPoint("BOTTOMRIGHT", self.Health, "BOTTOMRIGHT", 0, 0)
	bar.colorPower = true
	bar.smoothing = Smoothing()
	-- oUF falls back to the game's pair table, which on this client only pairs a
	-- druid's mana with Lunar Power. Cat and bear form hide mana here.
	local power = Enum.PowerType
	bar.displayPairs = { DRUID = { [power.Energy] = true, [power.Rage] = true } }

	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.6)

	self.AdditionalPower = bar
	return bar
end

function Build.AlternativePower(self)
	local bar = CreateFrame("StatusBar", nil, self.Health)
	bar:SetStatusBarTexture(Module.Texture())
	bar:SetStatusBarColor(0.7, 0.7, 0.6)
	bar:SetHeight(4)
	bar:SetFrameLevel(self.Health:GetFrameLevel() + 3)
	bar:SetPoint("TOPLEFT", self.Health, "TOPLEFT", 0, 0)
	bar:SetPoint("TOPRIGHT", self.Health, "TOPRIGHT", 0, 0)

	local bg = bar:CreateTexture(nil, "BACKGROUND")
	bg:SetAllPoints()
	bg:SetColorTexture(0, 0, 0, 0.6)

	self.AlternativePower = bar
	return bar
end
