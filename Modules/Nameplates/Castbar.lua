--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Nameplates/Castbar.lua
	Purpose:
		The slim castbar under a nameplate: its icon, padlock, spell name and time,
		who the cast is aimed at, who interrupted it, and the glow around a cast
		that is aimed at you or that the game calls important.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Nameplates")

local oUF = K.oUF
local CreateFrame = CreateFrame
local UnitIsUnit = UnitIsUnit
local UnitName = UnitName
local UnitIsPlayer = UnitIsPlayer
local UnitClass = UnitClass
local IsSecret = K.IsSecret
local UnitNameFromGUID = UnitNameFromGUID
local UnitClassFromGUID = UnitClassFromGUID
local PlayerIsSpellTarget = PlayerIsSpellTarget
local C_Spell = C_Spell

-- Defined in Core.lua.
local IsNameOnlyUnit = Module.IsNameOnlyUnit

local GAP = 6
local CAST_COLOR = K.CastColors.cast -- normal cast (gold / yellow)

-- A failed or interrupted cast goes red.
local FAIL_COLOR = K.CastColors.fail

-- oUF asks this before every cast event and shows the bar after PostCastStart,
-- so a hide there was undone at once. A friendly name-only plate has no bar to
-- hang a cast on, so its cast events stop here and the bar stays hidden.
-- Read fresh rather than from __nameOnly. On a new spawn oUF can run the
-- castbar before the health update that sets it, so a recycled plate still
-- held the last unit's state and hid an enemy's cast or showed a friend's.
local function CastShouldShow(cast, unit)
	local owner = cast.__owner
	if not owner or owner.__unit ~= unit then
		return false
	end
	-- A totem or minion badge (Extras.lua) has no bar to hang a cast on.
	-- Worked out here if need be, since this can run before the health update does it.
	if Module.UpdateBadge and Module.UpdateBadge(owner) then
		cast:Hide()
		return false
	end
	local nameOnly = owner.__previewNameOnly
	if nameOnly == nil then
		nameOnly = IsNameOnlyUnit(unit)
	end
	if nameOnly then
		cast:Hide()
		return false
	end
	return true
end

-- Who the cast is aimed at, in a line under the bar. Read at cast start and again
-- when the caster changes target mid-cast. The name can come back secret, which
-- SetText still draws, but then it cannot be compared or coloured, so it shows plain.
local YOU_TEXT = _G.YOU or "You"
local YOU_COLOR = { 1, 0.35, 0.3 }

local function UpdateCastTarget(cast, unit)
	local text = cast.TargetText
	if not text then
		return
	end
	local target = unit .. "target"
	local name = UnitName(target)
	if IsSecret(name) then
		text:SetText(name)
		text:SetTextColor(1, 1, 1)
		return
	end
	if not name or name == "" then
		text:SetText("")
		return
	end
	local isMe = UnitIsUnit(target, "player")
	if not IsSecret(isMe) and isMe then
		text:SetText(YOU_TEXT)
		text:SetTextColor(YOU_COLOR[1], YOU_COLOR[2], YOU_COLOR[3])
		return
	end
	text:SetText(name)
	-- NPC targets, and any answer that comes back secret, stay white.
	local color
	local isPlayer = UnitIsPlayer(target)
	if not IsSecret(isPlayer) and isPlayer then
		local _, class = UnitClass(target)
		color = not IsSecret(class) and class and oUF.colors.class[class]
	end
	if color then
		text:SetTextColor(color:GetRGB())
	else
		text:SetTextColor(1, 1, 1)
	end
end

-- The glow around the bar: red for a cast aimed at you, purple for a spell the
-- game calls important. Both answers can be secret, so they are never tested,
-- only handed to SetAlphaFromBoolean. The purple ring sits in a holder that takes
-- the opposite of "aimed at you", so red replaces it without reading either one.
local IMPORTANT_COLOR = { 0.72, 0.42, 1 }
local GLOW_FILE = K.MediaFolder .. "Textures\\AuraShadow.tga"
local GLOW_SIZE = 4 -- also the slice margin of the art, the same width as K.CreateShadow

-- One sliced texture instead of K.CreateShadow's backdrop, since these are made
-- in the middle of a fight, on the first cast that needs them.
local function CreateGlow(cast, color)
	local glow = CreateFrame("Frame", nil, cast)
	glow:SetPoint("TOPLEFT", cast, "TOPLEFT", -GLOW_SIZE, GLOW_SIZE)
	glow:SetPoint("BOTTOMRIGHT", cast, "BOTTOMRIGHT", GLOW_SIZE, -GLOW_SIZE)
	-- Over the bar's black shadow, under its text.
	glow:SetFrameLevel(cast:GetFrameLevel())
	local ring = glow:CreateTexture(nil, "BORDER")
	ring:SetTexture(GLOW_FILE)
	ring:SetTextureSliceMargins(GLOW_SIZE, GLOW_SIZE, GLOW_SIZE, GLOW_SIZE)
	ring:SetVertexColor(color[1], color[2], color[3])
	ring:SetAllPoints(glow)
	glow.__ring = ring
	return glow
end

local function SetImportantGlow(cast, important)
	local glow = cast.__importantGlow
	if not IsSecret(important) and not important then
		if glow then
			glow:Hide()
		end
		return
	end
	if not glow then
		glow = CreateGlow(cast, IMPORTANT_COLOR)
		cast.__importantGlow = glow
	end
	glow.__ring:SetAlphaFromBoolean(important, 1, 0)
	glow:Show()
end

-- After SetImportantGlow, since it also decides whether that one may show.
local function SetAimedGlow(cast, aimed)
	local glow, importantGlow = cast.__aimedGlow, cast.__importantGlow
	if not IsSecret(aimed) and not aimed then
		if glow then
			glow:Hide()
		end
		if importantGlow then
			importantGlow:SetAlpha(1)
		end
		return
	end
	if not glow then
		glow = CreateGlow(cast, YOU_COLOR)
		cast.__aimedGlow = glow
	end
	glow.__ring:SetAlphaFromBoolean(aimed, 1, 0)
	glow:Show()
	if importantGlow then
		importantGlow:SetAlphaFromBoolean(aimed, 0, 1)
	end
end

local function UpdateAimedGlow(cast, unit)
	if cast.__aimedOn then
		SetAimedGlow(cast, PlayerIsSpellTarget(unit))
	else
		SetAimedGlow(cast, false)
	end
end

local function UpdateImportantGlow(cast, spellID)
	if cast.__importantOn and (IsSecret(spellID) or spellID) then
		SetImportantGlow(cast, C_Spell.IsSpellImportant(spellID))
	else
		SetImportantGlow(cast, false)
	end
end

local function ClearCastGlow(cast)
	SetImportantGlow(cast, false)
	SetAimedGlow(cast, false)
end

local function OnCastStart(cast, unit, spellID, notInterruptible)
	-- An interrupt turns the duration binding off so the old cast stops counting
	-- down, so bring it back for the new one.
	cast.__failed = nil
	UpdateCastTarget(cast, unit)
	UpdateImportantGlow(cast, spellID)
	UpdateAimedGlow(cast, unit)
	-- Green while channelling, as Blizzard paints it.
	cast.__channel = K.IsChanneling(unit)
	if cast.Time and cast.Time.binding then
		cast.Time.binding:SetEnabled(true)
	end
	K.ColorCastBar(cast, notInterruptible)
end

local function OnCastInterruptible(cast, _, _, notInterruptible)
	-- A bar held on screen after an interrupt keeps its red.
	if cast.__failed then
		return
	end
	K.ColorCastBar(cast, notInterruptible)
end

-- A failed or interrupted cast goes red and fills, and its timer stops. The timer
-- text belongs to a client side duration binding that keeps counting the original
-- cast down over anything we write, so it has to be switched off, the same as on
-- the unit frame castbars.
local function OnCastFail(cast)
	cast:SetStatusBarColor(FAIL_COLOR[1], FAIL_COLOR[2], FAIL_COLOR[3])
	cast.__failed = true
	ClearCastGlow(cast)
	if cast.TargetText then
		cast.TargetText:SetText("")
	end
	if cast.Time then
		if cast.Time.binding then
			cast.Time.binding:SetEnabled(false)
		end
		cast.Time:SetText("")
	end
	cast:SetMinMaxValues(0, 1)
	cast:SetValue(1)
end

-- How long a kicked or failed cast stays up while Show Interrupter is on. Without
-- a hold oUF hides the bar on the next frame, too soon to read a name.
local INTERRUPT_HOLD = 1.5
local INTERRUPTED_TEXT = _G.INTERRUPTED or "Interrupted"
local INTERRUPTED_BY_TEXT = _G.SPELL_INTERRUPTED_BY or "Interrupted: %s"
local UNKNOWN_NAME = _G.UNKNOWNOBJECT

-- "Interrupted: Name" in the interrupter's class colour, the way the game's own
-- castbar words it. oUF has already written plain "Interrupted", which stays when
-- the GUID or name comes back secret, empty or unknown.
local function InterrupterText(guid)
	if IsSecret(guid) or not guid or guid == "" then
		return nil
	end
	local name = UnitNameFromGUID(guid)
	if IsSecret(name) or not name or name == "" or name == UNKNOWN_NAME then
		return nil
	end
	-- A pet or NPC interrupter has no class and keeps the plain text colour.
	local _, class = UnitClassFromGUID(guid)
	if not IsSecret(class) and class and K.ClassColors[class] then
		name = K.ClassColorText(class, name)
	end
	return INTERRUPTED_BY_TEXT:format(name)
end

local function OnCastInterrupted(cast, _, _, interruptedBy)
	OnCastFail(cast)
	if cast.Text then
		cast.Text:SetText(InterrupterText(interruptedBy) or INTERRUPTED_TEXT)
	end
end

local function ConfigureCastbar(self, db)
	local cast = self.Castbar
	if not cast then
		return
	end
	local height = db.CastbarHeight
	cast:SetHeight(height)
	cast.IconHolder:SetSize(height, height)
	cast.Shield:SetSize(height * 0.9 * (63 / 76), height * 0.9)
	local size, style = db.NameSize - 1, K.FontOutlineStyle()
	K.SetFont(cast.Text, size, style)
	K.SetFont(cast.Time, size, style)
	if cast.TargetText then
		K.SetFont(cast.TargetText, size, style)
		cast.TargetText:SetWidth(db.Width)
	end
	cast.timeToHold = db.InterruptName and INTERRUPT_HOLD or nil
	cast.PostCastInterrupted = db.InterruptName and OnCastInterrupted or OnCastFail

	local changed = cast.__aimedOn ~= db.CastOnYou or cast.__importantOn ~= db.CastImportant
	cast.__aimedOn, cast.__importantOn = db.CastOnYou, db.CastImportant
	-- A cast already on screen is read again, so the glow comes or goes at once.
	if changed and self.isNamePlate and cast.ForceUpdate and cast:IsVisible() and not cast.__failed then
		cast:ForceUpdate()
	end
end

local function BuildCastbar(self)
	if not C.Nameplate.ShowCastbar then
		return
	end
	local cast = CreateFrame("StatusBar", nil, self)
	cast:SetStatusBarTexture(K.GetTexture(C.Unitframe and C.Unitframe.Texture or "KkthnxUI"))
	cast:SetStatusBarColor(CAST_COLOR[1], CAST_COLOR[2], CAST_COLOR[3])
	cast:SetPoint("TOPLEFT", self.Health, "BOTTOMLEFT", 0, -GAP)
	cast:SetPoint("TOPRIGHT", self.Health, "BOTTOMRIGHT", 0, -GAP)
	K.CreateBackground(cast, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateShadow(cast)
	cast.PostCastStart = OnCastStart
	cast.ShouldShow = CastShouldShow
	cast.PostCastInterruptible = OnCastInterruptible
	cast.PostCastFail = OnCastFail
	cast.PostCastStop = ClearCastGlow

	-- Square icon box to the left, matched to the castbar height.
	local iconHolder = CreateFrame("Frame", nil, cast)
	cast.IconHolder = iconHolder
	iconHolder:SetPoint("RIGHT", cast, "LEFT", -GAP, 0)
	K.CreateBackground(iconHolder, K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.CreateShadow(iconHolder)
	local icon = iconHolder:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("TOPLEFT", 1, -1)
	icon:SetPoint("BOTTOMRIGHT", -1, 1)
	icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
	cast.Icon = icon

	-- Padlock over the bar while the cast cannot be interrupted, oUF drives its
	-- alpha from notInterruptible.
	local shield = cast:CreateTexture(nil, "OVERLAY")
	shield:SetAtlas("UI-CharacterCreate-PadLock", false)
	shield:SetPoint("CENTER", cast, "CENTER", 0, 0)
	shield:SetAlpha(0)
	cast.Shield = shield

	-- Spell name (left) and remaining time (right).
	local name = self:CreateFontString(nil, "OVERLAY")
	name:SetParent(cast)
	name:SetPoint("LEFT", cast, "LEFT", 3, 0)
	name:SetJustifyH("LEFT")
	-- One line, cut with an ellipsis. A long spell name otherwise wraps and
	-- spills out of the bar.
	name:SetWordWrap(false)
	cast.Text = name

	local time = self:CreateFontString(nil, "OVERLAY")
	time:SetParent(cast)
	time:SetPoint("RIGHT", cast, "RIGHT", -3, 0)
	time:SetJustifyH("RIGHT")
	cast.Time = time
	name:SetPoint("RIGHT", time, "LEFT", -4, 0)

	if C.Nameplate.CastTarget then
		local target = self:CreateFontString(nil, "OVERLAY")
		target:SetParent(cast)
		target:SetPoint("TOP", cast, "BOTTOM", 0, -3)
		target:SetWordWrap(false)
		cast.TargetText = target
	end

	self.Castbar = cast
	ConfigureCastbar(self, C.Nameplate)
end

-- For Style.lua, which keeps them as locals.
Module.BuildCastbar = BuildCastbar
Module.ConfigureCastbar = ConfigureCastbar
Module.UpdateCastTarget = UpdateCastTarget
Module.UpdateAimedGlow = UpdateAimedGlow

-- For the test plates, which have no real cast to ask about.
function Module.PreviewCastGlow(cast, aimed, important)
	SetImportantGlow(cast, important and cast.__importantOn)
	SetAimedGlow(cast, aimed and cast.__aimedOn)
end
