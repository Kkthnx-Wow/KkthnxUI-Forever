--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Texts.lua
	Purpose:
		Text on and around a unit: the name above the health bar, and the health and
		power values centered on their bars.

		Health and power numbers can be secret, which rules out string.format and
		arithmetic on them. So the values are not tags: the bar's PostUpdate feeds
		them to SetFormattedText, a C call that accepts secret arguments. Percentages
		come from UnitHealthPercent and UnitPowerPercent with the ScaleTo100 curve.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("UnitFrames")
local Build = Module.Build

local IsSecret = K.IsSecret
local AbbreviateNumbers = K.AbbreviateNumbers
local UnitHealthPercent = UnitHealthPercent
local UnitPowerPercent = UnitPowerPercent
local UnitIsConnected = UnitIsConnected
local UnitIsDeadOrGhost = UnitIsDeadOrGhost

local SCALE_TO_100 = CurveConstants and CurveConstants.ScaleTo100
local UnitHealthMissing = UnitHealthMissing

-- A value centered on a bar sits about a pixel high: the font's line box keeps
-- room for descenders, and numbers have none. Measured on the player health
-- bar.
local BAR_TEXT_NUDGE = -1

-- At a low UI scale the game draws a font no smaller than a set height: at
-- scale 0.533 every size from 8 to 13 came back as 14. exact shrinks the text
-- to the asked size with text scale, which applies after that floor.
local function NewText(parent, size, exact)
	local text = parent:CreateFontString(nil, "OVERLAY")
	K.SetFont(text, size, K.FontOutlineStyle())
	text:SetWordWrap(false)
	if exact and size then
		K.ShrinkToAskedSize(text, size)
	end
	return text
end
Module.NewText = NewText

-- How far a GradientLabel strip of this font size stands above its bar, for
-- layouts worked out before any frame exists. The spare font string is measured
-- the way the strips are.
local probe
function Module.StripLift(size)
	if not probe then
		probe = UIParent:CreateFontString(nil, "OVERLAY")
		probe:Hide()
	end
	K.SetFont(probe, size or 12, K.FontOutlineStyle())
	return 1 + K.DrawnFontSize(probe) + 6
end

-- A centered label on a gradient strip above the anchor, as wide as the anchor.
-- Shared by the name (over the health bar) and the level (over the portrait).
-- Returns the font string, with the strip as text.BG.
function Module.GradientLabel(self, anchor, size)
	local text = NewText(self, size or 12, self.__kkuiExactText)
	text:SetJustifyH("CENTER")

	local shade = K.CreateTextShade(self, "BACKGROUND", -2)
	-- From the height the text really draws at, so the gap to the bar is the same
	-- on every frame whatever size was asked for.
	local height = K.DrawnFontSize(text) + 6
	-- Clear of the border, so the name sits low with no wide gap underneath.
	local bottom = 1

	-- The height is fixed and not taken from the text, which would collapse the
	-- strip on a frame whose name has not come in yet.
	local holder = shade.Holder
	holder:SetPoint("LEFT", anchor, "LEFT", 0, 0)
	holder:SetPoint("RIGHT", anchor, "RIGHT", 0, 0)
	holder:SetPoint("BOTTOM", anchor, "TOP", 0, bottom)
	holder:SetHeight(height)

	-- Pinned to both edges, so a long name is cut off with an ellipsis and never
	-- runs over the neighbors.
	text:SetPoint("LEFT", holder, "LEFT", 0, 0)
	text:SetPoint("RIGHT", holder, "RIGHT", 0, 0)

	shade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	shade:Show()
	-- The upward stack anchors to the holder. The shade table is not a region.
	text.BG = holder
	-- Kept so a castbar laid over the strip can fade it out while it runs.
	text.Shade = shade

	return text
end

-- Names

function Build.Name(self, size, tag)
	local name = Module.GradientLabel(self, self.Health or self, size or 12)
	-- The explicit |r closes the name color so the AFK flag keeps its own gray.
	tag = tag or "[kkui:namecolor][kkui:name]|r[kkui:afkdnd]"
	-- An overlay portrait has no box for the level strip, so the level leads the
	-- name.
	if self.__kkuiLevelInName then
		tag = (self.mystyle == "player" and "[kkui:playerlevel<$ ]" or "[kkui:smartlevel<$ ]") .. tag
	end
	self:Tag(name, tag)
	self.Name = name
	-- Onto the upward stack, so debuffs sit above the gradient and not on it.
	self.__stackUp = name.BG or name
	return name
end

-- Name on the health bar itself. Group and companion frames are laid out by a
-- header or packed tight, so nothing may spill outside the frame.
function Build.NameCenter(self, size, yOffset, tag, rightPad)
	local name = NewText(self.Health, size or 11)
	-- LEFT plus RIGHT cuts long names off at the bar and centers them vertically,
	-- so a yOffset is enough to share the bar with the health value. A rightPad
	-- left-aligns the name and keeps room on the right for that value.
	name:SetJustifyH(rightPad and "LEFT" or "CENTER")
	name:SetPoint("LEFT", self.Health, "LEFT", 3, yOffset or 0)
	name:SetPoint("RIGHT", self.Health, "RIGHT", -(rightPad or 3), yOffset or 0)
	self:Tag(name, tag or "[kkui:namecolor][kkui:name]")
	self.Name = name
	return name
end

-- Bar values

local function UpdateHealthText(element, unit, cur)
	local text = element.__kkuiText
	if not text then
		return
	end

	if not UnitIsConnected(unit) then
		text:SetText(PLAYER_OFFLINE)
		return
	end
	if UnitIsDeadOrGhost(unit) then
		text:SetText(DEAD)
		return
	end

	local mode = C.Unitframe.HealthFormat
	if element.__kkuiPercentOnly then
		text:SetFormattedText("%d%%", UnitHealthPercent(unit, true, SCALE_TO_100))
	elseif mode == "Current" then
		text:SetText(AbbreviateNumbers(cur))
	elseif mode == "Percent" then
		local perc = UnitHealthPercent(unit, true, SCALE_TO_100)
		-- Full health reads as the value alone.
		if not IsSecret(perc) and perc >= 100 then
			text:SetText(AbbreviateNumbers(cur))
		else
			text:SetFormattedText("%d%%", perc)
		end
	else
		local perc = UnitHealthPercent(unit, true, SCALE_TO_100)
		if not IsSecret(perc) and perc >= 100 then
			text:SetText(AbbreviateNumbers(cur))
		else
			text:SetFormattedText("%s - %d%%", AbbreviateNumbers(cur), perc)
		end
	end
end

-- Alpha 0 at an empty bar, 1 from the first point of power up.
local emptyHideCurve
local function EmptyHideCurve()
	if emptyHideCurve == nil then
		emptyHideCurve = false
		if C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
			local curve = C_CurveUtil.CreateCurve()
			curve:SetType(Enum.LuaCurveType.Step)
			curve:AddPoint(0, 0)
			curve:AddPoint(0.0001, 1)
			emptyHideCurve = curve
		end
	end
	return emptyHideCurve or nil
end

local function UpdatePowerText(element, unit, cur)
	local text = element.__kkuiText
	if not text then
		return
	end

	-- The health text already says Offline or Dead.
	if not UnitIsConnected(unit) or UnitIsDeadOrGhost(unit) then
		text:SetText("")
		return
	end

	-- An empty bar already says zero. Power is secret even on the player and
	-- cannot be compared, so a curve on the percent turns the text off at empty.
	local curve = EmptyHideCurve()
	if curve then
		text:SetAlpha(UnitPowerPercent(unit, nil, false, curve))
	end

	-- A nil power type means whatever the bar is showing, and unmodified false
	-- makes the number match the fill and not the raw value.
	local mode = C.Unitframe.PowerFormat
	if mode == "Current" then
		text:SetText(AbbreviateNumbers(cur))
	elseif mode == "Percent" then
		text:SetFormattedText("%d%%", UnitPowerPercent(unit, nil, false, SCALE_TO_100))
	else
		text:SetFormattedText("%s  %d%%", AbbreviateNumbers(cur), UnitPowerPercent(unit, nil, false, SCALE_TO_100))
	end
end

-- Turns the health fraction into an alpha, so the missing health fades out at
-- full health without a test on a hidden number.
local deficitAlpha
local function DeficitAlpha()
	if deficitAlpha == nil then
		deficitAlpha = false
		if C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
			-- Shown at any missing health, gone at exactly full. A steep ramp and not a
			-- step, so the result does not depend on how a step curve snaps.
			local curve = C_CurveUtil.CreateCurve()
			curve:SetType(Enum.LuaCurveType.Linear)
			curve:AddPoint(0, 1)
			curve:AddPoint(0.9999, 1)
			curve:AddPoint(1, 0)
			deficitAlpha = curve
		end
	end
	return deficitAlpha or nil
end

-- For the raid and party values. The mode lives on the bar, so each can have
-- its own.
local function UpdateModeHealthText(element, unit, cur)
	local text = element.__kkuiText
	if not text then
		return
	end
	text:SetAlpha(1)
	if not UnitIsConnected(unit) then
		text:SetText(PLAYER_OFFLINE)
		return
	end
	if UnitIsDeadOrGhost(unit) then
		text:SetText(DEAD)
		return
	end
	local mode = element.__kkuiMode
	if mode == "Deficit" then
		text:SetFormattedText("-%s", AbbreviateNumbers(UnitHealthMissing(unit)))
		local curve = DeficitAlpha()
		if curve then
			text:SetAlpha(UnitHealthPercent(unit, true, curve))
		end
	elseif mode == "Percent" then
		text:SetFormattedText("%d%%", UnitHealthPercent(unit, true, SCALE_TO_100))
	else
		text:SetText(AbbreviateNumbers(cur))
	end
end

-- The second value is true when the group has a mode of its own and does not
-- follow the shared Health Format. "Default" on the party follows it.
local function HealthTextMode(group)
	local mode = group and C.Unitframe[group].HealthText
	if group == "Raid" then
		return mode or "None", true
	end
	if mode and mode ~= "Default" then
		return mode, true
	end
	return C.Unitframe.HealthFormat, false
end

-- The text is made the first time one is wanted, and only hidden when it is
-- switched off.
function Module.ConfigureHealthText(self)
	local health = self.Health
	local want = health.__kkuiTextWant
	if not want then
		return
	end
	local mode, own = HealthTextMode(want.group)
	local text = health.__kkuiText
	if mode == "None" then
		health.PostUpdate, health.__kkuiMode, health.__kkuiPercentOnly = nil, nil, nil
		if text then
			text:SetAlpha(1)
			text:Hide()
		end
		return
	end

	if not text then
		-- Above the model on a frame with an overlay portrait.
		text = NewText(self.__kkuiTextLayer or health, want.size, self.__kkuiExactText)
		text:SetJustifyH("CENTER")
		if want.yOffset then
			text:SetPoint("LEFT", health, "LEFT", 3, want.yOffset)
			text:SetPoint("RIGHT", health, "RIGHT", -3, want.yOffset)
		else
			text:SetPoint("CENTER", health, "CENTER", 0, BAR_TEXT_NUDGE)
		end
		health.__kkuiText = text
	end
	-- Missing Health hides itself at full health through the alpha, and that stays
	-- until the next health update. Only a text that leaves such a mode is reset.
	if health.__kkuiMode and not own then
		text:SetAlpha(1)
	end
	text:Show()
	health.__kkuiPercentOnly = want.percentOnly
	health.__kkuiMode = own and mode or nil
	health.PostUpdate = own and UpdateModeHealthText or UpdateHealthText
	return text
end

-- percentOnly shows the percentage alone, full health included, whatever the
-- health format is set to.
function Build.HealthText(self, size, percentOnly)
	self.Health.__kkuiTextWant = { size = size or 12, percentOnly = percentOnly or nil }
	return Module.ConfigureHealthText(self)
end

-- Shares the bar with the name.
function Build.RaidHealthText(self, size, yOffset)
	self.Health.__kkuiTextWant = { group = "Raid", size = size or 9, yOffset = yOffset or 0 }
	return Module.ConfigureHealthText(self)
end

function Build.PartyHealthText(self, size)
	self.Health.__kkuiTextWant = { group = "Party", size = size or 11 }
	return Module.ConfigureHealthText(self)
end

-- The same for the power value, which also has to fit the bar's height.
function Module.ConfigurePowerText(self)
	local power = self.Power
	local size = power and power.__kkuiTextSize
	if not size then
		return
	end
	local text = power.__kkuiText
	if C.Unitframe.PowerFormat == "None" then
		power.PostUpdate = nil
		if text then
			text:Hide()
		end
		return
	end

	if not text then
		text = NewText(power, size)
		text:SetPoint("CENTER", power, "CENTER", 0, BAR_TEXT_NUDGE)
		text:SetJustifyH("CENTER")
		power.__kkuiText = text
	else
		text:SetTextScale(1)
	end
	-- A thin power bar is shorter than the font floor, so there the value draws at
	-- its real size.
	local _, drawn = text:GetFont()
	if drawn and drawn > power:GetHeight() then
		K.ShrinkToAskedSize(text, size)
	end
	text:Show()
	power.PostUpdate = UpdatePowerText
	return text
end

function Build.PowerText(self, size)
	if not self.Power then
		return
	end
	self.Power.__kkuiTextSize = size or 11
	return Module.ConfigurePowerText(self)
end
