--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Portrait.lua
	Purpose:
		The detached portrait box. It sits beside the unit and spans the whole
		frame height (health, gap, power), squared by the spawn pass.

		Three styles: a 3D model, the flat 2D face texture, or a class icon.

		Portrait Position Overlay puts the 3D model on the health bar instead,
		faded, so the frame loses the box. Only the model goes over the bar. A
		flat face or class icon stretched across a wide bar reads as nothing, so
		those keep the box whatever the position says.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame

-- SetPortraitTexture resets texcoords on every update, so the crop that trims
-- the transparent frame baked into the face art has to be reapplied afterwards.
-- Class atlases are already tight, so those are left alone.
local function CropPortrait(element)
	if element:GetAtlas() then
		return
	end
	element:SetTexCoord(0.15, 0.85, 0.15, 0.85)
end

-- The faded model on the health bar. A model is a frame, so it draws over the
-- bar's own text, which FinishOverlayPortrait moves back on top once the frame is built.
local function BuildOverlay(self)
	local health = self.Health
	-- Clipped to the bar so a tall model cannot spill over the border.
	local clip = CreateFrame("Frame", nil, health)
	clip:SetAllPoints(health)
	clip:SetClipsChildren(true)
	clip:SetFrameLevel(health:GetFrameLevel() + 1)
	local portrait = CreateFrame("PlayerModel", nil, clip)
	portrait:SetAllPoints(clip)
	-- A model ignores the alpha of the frame it sits in, so it fades itself.
	local alpha = C.Unitframe.PortraitOverlayAlpha or 0.35
	if portrait.SetModelAlpha then
		portrait:SetModelAlpha(alpha)
	end
	portrait:SetAlpha(alpha)
	-- The range fade scales the model from this, see Range.lua.
	self.__kkuiOverlayAlpha = alpha
	self.KKUI_PortraitOverlay = clip
	self.Portrait = portrait
	return portrait
end

-- Run after a style has built the whole frame. Everything the health bar draws
-- on its OVERLAY layer (values, role, leader and marker icons, the hover tint
-- and dispel wash) moves to a layer above the model, so it stays sharp over the
-- face. The fill and background stay below it.
function Module.FinishOverlayPortrait(self)
	local clip = self.KKUI_PortraitOverlay
	local health = self.Health
	if not clip or not health then
		return
	end
	local lift = CreateFrame("Frame", nil, health)
	lift:SetAllPoints(health)
	lift:SetFrameLevel(clip:GetFrameLevel() + 1)
	local regions = { health:GetRegions() }
	for i = 1, #regions do
		local region = regions[i]
		if region:GetDrawLayer() == "OVERLAY" then
			region:SetParent(lift)
		end
	end
	-- A frame with no name strip, such as the player with its name off, still
	-- needs its level somewhere. It takes the strip the name would have used.
	if self.__kkuiLevelInName and not self.Name then
		local level = Module.GradientLabel(self, health, 12)
		self:Tag(level, "[kkui:difficulty][kkui:level]")
		self.LevelText = level
	end
end

-- A unit's own Portrait Style, nil when it follows the shared one.
function Module.UnitPortraitStyle(cfg)
	local style = cfg.PortraitStyle
	if style and style ~= "Default" then
		return style
	end
end

-- Whether a portrait of this style goes over the health bar. style is a unit's
-- own Portrait Style, nil for the shared one.
function Module.PortraitOverlay(style)
	style = style or C.Unitframe.PortraitStyle
	return C.Unitframe.Portrait and C.Unitframe.PortraitPosition == "Overlay" and style == "3D"
end

-- side is "left" or "right", relative to the unit frame. Standalone units get
-- their square width set later from the real frame height, header children (party)
-- have no such pass, so they pass an explicit width here. style overrides the
-- shared Portrait Style for one unit (party has its own), nil follows it.
function Build.Portrait(self, side, width, style)
	if not C.Unitframe.Portrait then
		return
	end
	style = style or C.Unitframe.PortraitStyle
	if Module.PortraitOverlay(style) then
		BuildOverlay(self)
		return
	end

	local holder = CreateFrame("Frame", nil, self)
	holder:SetPoint("TOP", self, "TOP", 0, 0)
	holder:SetPoint("BOTTOM", self, "BOTTOM", 0, 0)
	if side == "right" then
		holder:SetPoint("LEFT", self, "RIGHT", Module.GAP, 0)
	else
		holder:SetPoint("RIGHT", self, "LEFT", -Module.GAP, 0)
	end
	if width then
		holder:SetWidth(width)
	end
	K.CreateBackground(holder, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)

	local portrait

	if style == "3D" then
		portrait = CreateFrame("PlayerModel", nil, holder)
		portrait:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
		portrait:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)

		-- A 3D model draws over textures on the same frame, so the border has to
		-- live on an overlay frame stacked above the model.
		local overlay = CreateFrame("Frame", nil, holder)
		overlay:SetAllPoints()
		overlay:SetFrameLevel(portrait:GetFrameLevel() + 2)
		K.CreateBorder(overlay)
		holder.Overlay = overlay
	else
		portrait = holder:CreateTexture(nil, "ARTWORK")
		portrait:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
		portrait:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
		portrait.showClass = style == "Class"
		portrait.PostUpdate = CropPortrait
		K.CreateBorder(holder)
	end

	self.Portrait = portrait
	self.PortraitHolder = holder
	return holder
end

-- Level text on the portrait, so the name above the health bar stays clean.
function Build.PortraitLevel(self)
	-- The player may hide their own level. Every other frame keeps it.
	if self.mystyle == "player" and C.Unitframe.Player.ShowLevel == false then
		return
	end
	local holder = self.PortraitHolder
	if not holder then
		-- No box to label. The name strip carries the level instead, see Build.Name.
		if self.KKUI_PortraitOverlay then
			self.__kkuiLevelInName = true
		end
		return
	end

	-- Centered level on the gradient strip above the portrait, using the exact
	-- same helper as the name over the health bar so they match.
	local level = Module.GradientLabel(self, holder, 12)
	self:Tag(level, "[kkui:difficulty][kkui:level]")
	self.LevelText = level
	return level
end
