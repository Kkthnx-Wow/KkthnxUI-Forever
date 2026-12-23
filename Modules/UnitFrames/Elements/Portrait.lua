--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Portrait.lua
	Purpose:
		The portrait box beside the unit, as tall as the whole frame. Styles: a 3D
		model, the 2D face, the game's class icon, or our class icons, painted
		(Media/Textures/ClassIcons.tga) or in crayon (ClassIconsCrayon.tga).

		Portrait Position Overlay puts the 3D model on the health bar, faded, and
		drops the box. The flat styles keep the box, as a face stretched across a wide
		bar reads as nothing.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local CreateFrame = CreateFrame
local UnitClass = UnitClass
local UnitGUID = UnitGUID
local UnitIsConnected = UnitIsConnected
local UnitIsPlayer = UnitIsPlayer
local UnitIsUnit = UnitIsUnit
local UnitIsVisible = UnitIsVisible
local C_Timer = C_Timer
local GetTime = GetTime
local hooksecurefunc = hooksecurefunc
local IsSecret = K.IsSecret
local math_floor = math.floor

-- One sheet per style, made by Tools/class-icons.py: a 3 x 3 grid of 64 pixel
-- icons on a 256 sheet, in alphabetical order. UI textures get no mipmaps, so
-- they are stored at about the size they are drawn. Each square stops half a
-- texel short of its cell edge, so filtering never picks up the next icon.
local CLASS_ART_FILES = {
	ClassArt = K.MediaFolder .. "Textures\\ClassIcons.tga",
	ClassCrayon = K.MediaFolder .. "Textures\\ClassIconsCrayon.tga",
}
local CLASS_ART = {}
do
	local order = { "DRUID", "HUNTER", "MAGE", "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR" }
	local cell, sheet, half = 64, 256, 0.5
	for i = 1, #order do
		local col, row = (i - 1) % 3, math_floor((i - 1) / 3)
		CLASS_ART[order[i]] = {
			(col * cell + half) / sheet,
			((col + 1) * cell - half) / sheet,
			(row * cell + half) / sheet,
			((row + 1) * cell - half) / sheet,
		}
	end
end

-- SetPortraitTexture resets the texcoords on every update, so the crop that
-- trims the transparent frame in the face art is applied again. Class atlases
-- are already tight.
local function CropPortrait(element)
	if element:GetAtlas() then
		return
	end
	element:SetTexCoord(0.15, 0.85, 0.15, 0.85)
end

-- NPCs have a class too, and oUF shows the icon for any unit with one. With
-- Class Icons for Players Only its class path is on for players only, and a
-- secret answer shows the face.
local function ShowClassForPlayers(element, unit)
	if C.Unitframe.ClassIconPlayersOnly == false then
		element.showClass = true
		return
	end
	local player = UnitIsPlayer(unit)
	element.showClass = not IsSecret(player) and player and true or false
end

-- Runs after oUF's class icon path and swaps the game's class atlas for the
-- icon from our sheet. oUF only sets the texture when the unit changes. A class
-- the sheet lacks keeps the game's icon, and a unit without one keeps its face.
local function PaintClassIcon(element, unit, hasStateChanged)
	if hasStateChanged then
		local _, class
		if element.showClass then
			_, class = UnitClass(unit)
		end
		local coords = not IsSecret(class) and class and CLASS_ART[class]
		element.__kkuiClassArt = coords and true or false
		if coords then
			element:SetTexture(element.__kkuiClassSheet)
			element:SetTexCoord(coords[1], coords[2], coords[3], coords[4])
		end
	end
	if not element.__kkuiClassArt then
		CropPortrait(element)
	end
end

-- oUF reloads a 3D model on every model or portrait event, and any reload
-- blanks the box for a frame or two, SetUnit without ClearModel as well. Some
-- units fire these events constantly (a bot in a raid sent about 31 of each a
-- second), so reloads are held back:
--   * a different unit, or one going offline or out of sight, loads at once
--   * the first model event within MODEL_READY seconds of a load reloads too,
--     because a model that was not ready when SetUnit ran stays blank
--   * after that, a burst of events reloads once it has been quiet for
--     MODEL_SETTLE seconds, or after MODEL_MAX_WAIT at most, so a real change
--     (a shapeshift, a mount) still shows
-- A model event never means a different unit, so a secret GUID does not matter.
local MODEL_EVENTS = { UNIT_MODEL_CHANGED = true, UNIT_PORTRAIT_UPDATE = true, PORTRAITS_UPDATED = true }
local MODEL_READY = 2
local MODEL_SETTLE = 0.5
local MODEL_MAX_WAIT = 3

local function LoadModel(element, unit, isAvailable, fresh)
	element.__kkuiReadyBy = fresh and GetTime() + MODEL_READY or nil
	if fresh then
		element.__kkuiLoadedAt = GetTime()
	end
	element.__kkuiBurstStart = nil
	element.__kkuiGuid = UnitGUID(unit)
	element.__kkuiAvailable = isAvailable
	if not isAvailable then
		element:SetCamDistanceScale(0.25)
		element:SetPortraitZoom(0)
		element:SetPosition(0, 0, 0.25)
		element:ClearModel()
		element:SetModel([[Interface\Buttons\TalkToMeQuestionMark.m2]])
	else
		element:SetCamDistanceScale(1)
		element:SetPortraitZoom(1)
		element:SetPosition(0, 0, 0)
		element:ClearModel()
		element:SetUnit(unit)
	end
end

-- One timer per portrait. A new event in the burst only moves the due time,
-- which the timer checks when it runs.
local function SettleModel(self)
	local element = self.Portrait
	element.__kkuiSettle = nil
	local start = element.__kkuiBurstStart
	if not start then
		-- A load since the burst began already did the work.
		return
	end
	local now = GetTime()
	local left = element.__kkuiDue - now
	-- A sliver of time left counts as due.
	if left > 0.05 and now - start < MODEL_MAX_WAIT then
		element.__kkuiSettle = C_Timer.NewTimer(left, function()
			SettleModel(self)
		end)
		return
	end
	local unit = self.__unit
	if not unit or not element:IsVisible() then
		element.__kkuiBurstStart = nil
		return
	end
	LoadModel(element, unit, UnitIsConnected(unit) and UnitIsVisible(unit), false)
end

-- nil when it cannot be known. The game returns nothing for pairs it does not
-- compare (a nameplate and a focus target) and a secret in dungeons and raids.
local function IsSameUnit(unit, other)
	if unit == other then
		return true
	end
	local same = UnitIsUnit(unit, other)
	if not IsSecret(same) and same ~= nil then
		return same
	end
	local guid, otherGuid = UnitGUID(unit), UnitGUID(other)
	if IsSecret(guid) or IsSecret(otherGuid) or not guid or not otherGuid then
		return nil
	end
	return guid == otherGuid
end

-- Replaces oUF's update for model portraits, same results apart from the wait.
local function UpdateModel(self, event, eventUnit)
	local unit = self.__unit
	if not unit then
		return
	end
	local element = self.Portrait
	-- Target of target and focus target hear the model events of every unit. Those
	-- of somebody else are dropped. One that cannot be told counts only within
	-- MODEL_READY seconds of a load, when it may be the sign our model is ready.
	if MODEL_EVENTS[event] and eventUnit and self:IsEventless() then
		local same = IsSameUnit(unit, eventUnit)
		if same == false then
			return
		end
		if same == nil and GetTime() - (element.__kkuiLoadedAt or 0) > MODEL_READY then
			return
		end
	end
	local isAvailable = UnitIsConnected(unit) and UnitIsVisible(unit)
	local sameAvailable = element.__kkuiAvailable == isAvailable

	if event == "OnUpdate" then
		-- As oUF: a secret GUID cannot be compared and counts as no change.
		local guid = UnitGUID(unit)
		local comparable = not IsSecret(guid) and not IsSecret(element.__kkuiGuid)
		if sameAvailable and (not comparable or element.__kkuiGuid == guid) then
			return
		end
	elseif MODEL_EVENTS[event] and sameAvailable then
		if not isAvailable then
			-- The question mark has nothing to refresh.
			return
		end
		local now = GetTime()
		if element.__kkuiReadyBy and now < element.__kkuiReadyBy then
			LoadModel(element, unit, isAvailable, false)
			return
		end
		element.__kkuiDue = now + MODEL_SETTLE
		if not element.__kkuiBurstStart then
			element.__kkuiBurstStart = now
		end
		if not element.__kkuiSettle then
			element.__kkuiSettle = C_Timer.NewTimer(MODEL_SETTLE, function()
				SettleModel(self)
			end)
		end
		return
	end

	LoadModel(element, unit, isAvailable, true)
end

-- A model ignores the alpha of the frame it sits in, so it fades itself.
local function SetOverlayAlpha(self)
	local portrait = self.Portrait
	local alpha = C.Unitframe.PortraitOverlayAlpha or 0.35
	if portrait.SetModelAlpha then
		portrait:SetModelAlpha(alpha)
	end
	portrait:SetAlpha(alpha)
	-- The range fade scales the model from this, see Range.lua.
	self.__kkuiOverlayAlpha = alpha
end

-- A model is a frame, so it draws over the bar's own text, which
-- FinishOverlayPortrait moves back on top.
local function BuildOverlay(self)
	local health = self.Health
	-- Clipped to the bar so a tall model cannot spill over the border.
	local clip = CreateFrame("Frame", nil, health)
	clip:SetAllPoints(health)
	clip:SetClipsChildren(true)
	clip:SetFrameLevel(health:GetFrameLevel() + 1)
	local portrait = CreateFrame("PlayerModel", nil, clip)
	portrait:SetAllPoints(clip)
	portrait.Override = UpdateModel
	self.KKUI_PortraitOverlay = clip
	self.Portrait = portrait
	SetOverlayAlpha(self)
	return portrait
end

-- A level that is left out leaves no empty strip above the portrait.
local function ShadeFollowsText(level)
	local text = level:GetText()
	level.Shade:SetShown(IsSecret(text) or (text ~= nil and text ~= ""))
end

local function LevelStrip(self, anchor)
	local level = Module.GradientLabel(self, anchor, 12)
	hooksecurefunc(level, "SetFormattedText", ShadeFollowsText)
	hooksecurefunc(level, "SetText", ShadeFollowsText)
	self:Tag(level, self.mystyle == "player" and "[kkui:playerlevel]" or "[kkui:smartlevel]")
	self.LevelText = level
	return level
end

-- Run after a style has built the whole frame. Everything the health bar draws
-- on its OVERLAY layer moves above the model. The fill and background stay
-- below it.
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
	-- Where a value made later goes, see Module.ConfigureHealthText.
	self.__kkuiTextLayer = lift
	-- A frame with no name strip, such as the player with its name off, shows its
	-- level on the strip the name would have used.
	if self.__kkuiLevelInName and not self.Name then
		LevelStrip(self, health)
	end
end

-- A unit's own Portrait Style, nil when it follows the shared one.
function Module.UnitPortraitStyle(cfg)
	local style = cfg.PortraitStyle
	if style and style ~= "Default" then
		return style
	end
end

-- style is a unit's own Portrait Style, nil for the shared one.
function Module.PortraitOverlay(style)
	style = style or C.Unitframe.PortraitStyle
	return C.Unitframe.Portrait and C.Unitframe.PortraitPosition == "Overlay" and style == "3D"
end

-- side is "left" or "right" of the unit frame. The spawn pass sets the width of
-- standalone units from the real frame height. Header children (party) have no
-- such pass and give a width here. style is as in Module.PortraitOverlay.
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
		portrait.Override = UpdateModel
		portrait:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
		portrait:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)

		-- A 3D model draws over textures on the same frame, so the border sits on a
		-- frame above it.
		local overlay = CreateFrame("Frame", nil, holder)
		overlay:SetAllPoints()
		overlay:SetFrameLevel(portrait:GetFrameLevel() + 2)
		K.CreateBorder(overlay)
		holder.Overlay = overlay
	else
		portrait = holder:CreateTexture(nil, "ARTWORK")
		portrait:SetPoint("TOPLEFT", holder, "TOPLEFT", 1, -1)
		portrait:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -1, 1)
		local sheet = CLASS_ART_FILES[style]
		if style == "Class" or sheet then
			portrait.PreUpdate = ShowClassForPlayers
			portrait.__kkuiPlayersOnly = C.Unitframe.ClassIconPlayersOnly ~= false
		end
		portrait.__kkuiClassSheet = sheet
		portrait.PostUpdate = sheet and PaintClassIcon or CropPortrait
		K.CreateBorder(holder)
	end

	self.Portrait = portrait
	self.PortraitHolder = holder
	return holder
end

-- Run before Module.ConfigureRange, which fades the model again for a unit out
-- of range.
function Module.ConfigurePortrait(self)
	local portrait = self.Portrait
	if not portrait then
		return
	end
	if self.KKUI_PortraitOverlay then
		if self.__kkuiOverlayAlpha ~= (C.Unitframe.PortraitOverlayAlpha or 0.35) then
			SetOverlayAlpha(self)
		end
	elseif portrait.PreUpdate == ShowClassForPlayers then
		local playersOnly = C.Unitframe.ClassIconPlayersOnly ~= false
		if portrait.__kkuiPlayersOnly ~= playersOnly then
			portrait.__kkuiPlayersOnly = playersOnly
			if self.unit and self:IsVisible() then
				portrait:ForceUpdate()
			end
		end
	end
end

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

	-- The same strip as the name over the health bar, so the two match.
	return LevelStrip(self, holder)
end
