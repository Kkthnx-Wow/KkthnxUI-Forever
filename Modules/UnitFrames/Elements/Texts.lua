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
function Module.GradientLabel(self, anchor, size)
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
	local bottom = 1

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
		tag = (self.mystyle == "player" and "[kkui:playerlevel<$ ]" or "[kkui:smartlevel<$ ]") .. tag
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

-- What a frame's health value shows. The second value is true when the group has
-- a mode of its own and does not follow the shared Health Format. "Default" on
-- the party keeps following it.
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

-- Set the health value up for the settings as they are now. The text is made the
-- first time one is wanted, and only hidden when it is switched off.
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

-- Health value, centred on the health bar. percentOnly shows the percentage
-- alone, full health included, whatever the health format is set to.
function Build.HealthText(self, size, percentOnly)
	self.Health.__kkuiTextWant = { size = size or 12, percentOnly = percentOnly or nil }
	return Module.ConfigureHealthText(self)
end

-- Health value for a raid frame, sharing the bar with the name.
function Build.RaidHealthText(self, size, yOffset)
	self.Health.__kkuiTextWant = { group = "Raid", size = size or 9, yOffset = yOffset or 0 }
	return Module.ConfigureHealthText(self)
end

-- Party health value.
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
	-- A thin power bar is shorter than the font floor, so the value spilled over
	-- its border. There it draws at its real size, like the small frames' text.
	local _, drawn = text:GetFont()
	if drawn and drawn > power:GetHeight() then
		K.ShrinkToAskedSize(text, size)
	end
	text:Show()
	power.PostUpdate = UpdatePowerText
	return text
end

-- Power value, centred on the power bar.
function Build.PowerText(self, size)
	if not self.Power then
		return
	end
	self.Power.__kkuiTextSize = size or 11
	return Module.ConfigurePowerText(self)
end
