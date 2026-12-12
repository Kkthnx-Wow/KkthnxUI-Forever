--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/Elements/Texts.lua
	Purpose:
		Text on and around a unit: the name above the health bar, and the health
		and power values centred on their bars.

		Midnight note: health and power numbers can be secret, which rules out
		string.format and any arithmetic on them. So the values are not tags. They
		are driven from the bar's own PostUpdate straight into SetFormattedText,
		which is a C call that accepts secret arguments. Percentages come from
		UnitHealthPercent / UnitPowerPercent with the ScaleTo100 curve rather than
		cur / max, for the same reason.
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

-- A value centred on a bar sits about a pixel high, the font's line box keeps
-- room for descenders below the glyphs, and numbers have none. Measured on the
-- player health bar (text centre 1 pixel above the fill centre), so bar values
-- are set this much lower.
local BAR_TEXT_NUDGE = -1

-- At a low UI scale the game draws a font no smaller than a set height on
-- screen. Measured at scale 0.533 every size from 8 to 13 came back as 14, so
-- smaller sizes changed nothing. exact shrinks the text back to the asked size
-- with text scale, which applies after that floor. Only the small frames ask for
-- it, the bigger ones keep the look they have always had.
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
-- layouts worked out before any frame exists (group spacing). Measured on one
-- spare font string the same way the strips measure themselves.
local probe
function Module.StripLift(size)
	if not probe then
		probe = UIParent:CreateFontString(nil, "OVERLAY")
		probe:Hide()
	end
	K.SetFont(probe, size or 12, K.FontOutlineStyle())
	return 1 + K.DrawnFontSize(probe) + 6
end

-- A centered label on a gradient toast strip that spans the anchor's width and
-- sits just above it. Shared by the name (over the health bar) and the level
-- (over the portrait) so both are laid out and sized identically. Returns the
-- font string, the strip is attached as text.BG.
--   self    the unit frame (owns the regions)
--   anchor  the frame the strip spans and sits above (health bar / portrait)
--   size    font size
--   yOffset gap between the anchor top and the label baseline
function Module.GradientLabel(self, anchor, size, yOffset)
	local text = NewText(self, size or 12, self.__kkuiExactText)
	text:SetJustifyH("CENTER")

	-- Our own gradient rather than the AftLevelup-ToastBG atlas, whose violet was
	-- baked into the art, so it matched nothing else and its colour and alpha could
	-- not be touched. Two mirrored halves give the same fade out to both edges.
	local shade = K.CreateTextShade(self, "BACKGROUND", -2)
	-- Sized from the height the text really draws at, so the name keeps the
	-- same gap to the bar on every frame whatever size it was asked for.
	local height = K.DrawnFontSize(text) + 6
	-- The strip starts just clear of the border, so the name sits low on it with
	-- no wide gap underneath.
	local bottom = (yOffset or 6) - 5

	-- Span the anchor width and sit above it at a fixed height. Sizing from the
	-- name fontstring instead (its TOP/BOTTOM) collapsed the strip to nothing on any
	-- frame whose name had not populated yet, so some party members showed no
	-- gradient while others did. A deterministic height keeps every frame identical.
	local holder = shade.Holder
	holder:SetPoint("LEFT", anchor, "LEFT", 0, 0)
	holder:SetPoint("RIGHT", anchor, "RIGHT", 0, 0)
	holder:SetPoint("BOTTOM", anchor, "TOP", 0, bottom)
	holder:SetHeight(height)

	-- The text is centred in the strip, and pinned to both of its edges so the
	-- label can never be wider than the bar it sits on. A single centre point
	-- let a long name run past the frame and over its neighbours, with both
	-- edges set it is cut off with an ellipsis.
	text:SetPoint("LEFT", holder, "LEFT", 0, 0)
	text:SetPoint("RIGHT", holder, "RIGHT", 0, 0)

	shade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	shade:Show()
	-- The holder is what the upward stack anchors to, so hand that over rather than
	-- the shade table, which is not a region.
	text.BG = holder
	-- Kept so a castbar laid over the strip can fade it out while it runs.
	text.Shade = shade
	-- Where the strip's top ends up above the anchor.
	holder.__kkuiLift = bottom + height

	return text
end

-- ---------------------------------------------------------------------------
-- Name
-- ---------------------------------------------------------------------------

-- Name above the health bar. Pushed onto the upward stack so it always sits
-- directly on top of health with nothing overlapping it.
function Build.Name(self, size, tag)
	-- Centered name on the gradient strip above the health bar.
	local name = Module.GradientLabel(self, self.Health or self, size or 12)
	-- The explicit |r closes the name colour so the AFK flag keeps its own grey.
	tag = tag or "[kkui:namecolor][kkui:name]|r[kkui:afkdnd]"
	-- An overlay portrait has no box for the level strip, so the level leads the name.
	if self.__kkuiLevelInName then
		tag = "[kkui:difficulty][kkui:level]|r " .. tag
	end
	self:Tag(name, tag)
	self.Name = name
	-- Push the name's gradient strip onto the upward stack so anything above the
	-- frame (debuffs) sits above the gradient, not on top of it.
	self.__stackUp = name.BG or name
	return name
end

-- Name on the health bar itself. Group and companion frames use this, they are
-- laid out by a header or packed tight, so nothing may spill outside the frame.
function Build.NameCenter(self, size, yOffset, tag, rightPad)
	local name = NewText(self.Health, size or 11)
	-- LEFT plus RIGHT bounds the text to the bar so long names clip instead of
	-- bleeding into the neighbouring frame. It also centres it vertically, so a
	-- yOffset is all we need to share the bar with the health value. A rightPad
	-- left-aligns the name and reserves room on the right for a health value.
	name:SetJustifyH(rightPad and "LEFT" or "CENTER")
	name:SetPoint("LEFT", self.Health, "LEFT", 3, yOffset or 0)
	name:SetPoint("RIGHT", self.Health, "RIGHT", -(rightPad or 3), yOffset or 0)
	self:Tag(name, tag or "[kkui:namecolor][kkui:name]")
	self.Name = name
	return name
end

-- ---------------------------------------------------------------------------
-- Bar values
-- ---------------------------------------------------------------------------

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
		-- Full health reads as just the value, no redundant 100%.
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

-- Alpha 0 at an empty bar, 1 from the first point of power up. Built once.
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

	-- The health text already says Offline or Dead, so the power bar stays blank
	-- rather than reading 0 0%.
	if not UnitIsConnected(unit) or UnitIsDeadOrGhost(unit) then
		text:SetText("")
		return
	end

	-- An empty bar already says zero. Rage sits there all day out of combat, and
	-- a lone 0 on it was noise. Power is secret even on the player, so it cannot
	-- be compared, and a curve on the percent turns the text off at empty instead.
	local curve = EmptyHideCurve()
	if curve then
		text:SetAlpha(UnitPowerPercent(unit, nil, false, curve))
	end

	-- nil power type means "whatever the bar is showing", and unmodified false so
	-- the number matches the fill rather than the raw value.
	local mode = C.Unitframe.PowerFormat
	if mode == "Current" then
		text:SetText(AbbreviateNumbers(cur))
	elseif mode == "Percent" then
		text:SetFormattedText("%d%%", UnitPowerPercent(unit, nil, false, SCALE_TO_100))
	else
		text:SetFormattedText("%s  %d%%", AbbreviateNumbers(cur), UnitPowerPercent(unit, nil, false, SCALE_TO_100))
	end
end

-- Health value, centred on the health bar. percentOnly shows the percentage
-- alone, full health included, whatever the health format is set to.
function Build.HealthText(self, size, yOffset, anchor, percentOnly)
	if C.Unitframe.HealthFormat == "None" then
		return
	end
	local text = NewText(self.Health, size or 12, self.__kkuiExactText)
	if anchor == "RIGHT" then
		text:SetPoint("RIGHT", self.Health, "RIGHT", -3, yOffset or 0)
		text:SetJustifyH("RIGHT")
	else
		text:SetPoint("CENTER", self.Health, "CENTER", 0, (yOffset or 0) + BAR_TEXT_NUDGE)
		text:SetJustifyH("CENTER")
	end

	self.Health.__kkuiText = text
	self.Health.__kkuiPercentOnly = percentOnly or nil
	self.Health.PostUpdate = UpdateHealthText
	self.HealthValue = text
	return text
end

-- Raid frame health value. Three looks, none of which compare or do arithmetic on
-- a hidden number, the missing health is handed to AbbreviateNumbers as it is,
-- and a curve turns the health fraction into an alpha so the deficit fades out at
-- full health without ever testing it.
local deficitAlpha
local function DeficitAlpha()
	if deficitAlpha == nil then
		deficitAlpha = false
		if C_CurveUtil and C_CurveUtil.CreateCurve and Enum.LuaCurveType then
			-- Fully shown at any missing health, gone at exactly full. A steep ramp
			-- over the last hundredth of a percent rather than a hard step, so the
			-- result does not depend on how a step curve snaps.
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

-- One updater for every compact health value. The mode lives on the bar so the
-- raid and the party can each have their own.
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

-- Health value for a raid frame, sharing the bar with the name. Off unless the
-- Raid health text option is set.
function Build.RaidHealthText(self, size, yOffset)
	local mode = C.Unitframe.Raid.HealthText
	if not mode or mode == "None" then
		return
	end
	local text = NewText(self.Health, size or 9)
	text:SetPoint("LEFT", self.Health, "LEFT", 3, yOffset or 0)
	text:SetPoint("RIGHT", self.Health, "RIGHT", -3, yOffset or 0)
	text:SetJustifyH("CENTER")
	self.Health.__kkuiText = text
	self.Health.__kkuiMode = mode
	self.Health.PostUpdate = UpdateModeHealthText
	self.HealthValue = text
	return text
end

-- Party health value. "Default" keeps following the shared Health Format, any
-- other mode uses the same compact looks as the raid.
function Build.PartyHealthText(self, size)
	local mode = C.Unitframe.Party.HealthText
	if not mode or mode == "Default" then
		return Build.HealthText(self, size)
	end
	if mode == "None" then
		return
	end
	local text = NewText(self.Health, size or 11)
	text:SetPoint("CENTER", self.Health, "CENTER", 0, BAR_TEXT_NUDGE)
	text:SetJustifyH("CENTER")
	self.Health.__kkuiText = text
	self.Health.__kkuiMode = mode
	self.Health.PostUpdate = UpdateModeHealthText
	self.HealthValue = text
	return text
end

-- Power value, centred on the power bar.
function Build.PowerText(self, size)
	if not self.Power or C.Unitframe.PowerFormat == "None" then
		return
	end
	size = size or 11
	-- A thin power bar is shorter than the font floor, so the value spilled over
	-- its border. There it draws at its real size, like the small frames' text.
	local text = NewText(self.Power, size, self.__kkuiExactText)
	local _, drawn = text:GetFont()
	if drawn and drawn > self.Power:GetHeight() then
		K.ShrinkToAskedSize(text, size)
	end
	text:SetPoint("CENTER", self.Power, "CENTER", 0, BAR_TEXT_NUDGE)
	text:SetJustifyH("CENTER")

	self.Power.__kkuiText = text
	self.Power.PostUpdate = UpdatePowerText
	self.PowerValue = text
	return text
end
