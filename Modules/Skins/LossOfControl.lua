--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/LossOfControl.lua
	Purpose:
		Restyle the alert that comes up in the middle of the screen when you are
		stunned, silenced, feared and so on: our border and crop on the icon, our
		font, a soft dark band with two thin red lines in place of the thick ones.

		The frame stays Blizzard's. It is an Edit Mode system, so it is never
		moved, shown or written to from here, and its own code still decides what
		it says. That code can be handed values hidden from addons, so nothing
		here reads the spell, its text or its time.

		Test() shows a stand-in of ours in the same place and the same skin. The
		real frame hides itself within a frame when nothing is wrong with you, and
		driving it from here would leave its state tainted.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:NewModule("LossOfControl")

local _G = _G
local CreateFrame = CreateFrame
local format = string.format
local GetTime = GetTime
local hooksecurefunc = hooksecurefunc
local max = math.max
local PlaySound = PlaySound
local UIParent = UIParent

-- How far the band and its lines run past the frame on each side. A long
-- message is wider than the frame.
local OVERHANG = 40
local LINE_HEIGHT = 1
local ICON_CROP = 0.08
local NAME_SIZE = 22
local TIME_SIZE = 20
-- The gap between the number and the word after it.
local TIME_GAP = 6
local TEST_SECONDS = 6
local TEST_ICON = 135860 -- the stun icon the game's own Edit Mode preview uses

-- A thin line, full in the middle and fading out to both sides.
local function FadingLine(frame, point, color)
	for i = 1, 2 do
		local line = frame:CreateTexture(nil, "BORDER")
		line:SetColorTexture(1, 1, 1)
		line:SetHeight(LINE_HEIGHT)
		K.DisablePixelSnap(line)
		if i == 1 then
			line:SetPoint(point .. "LEFT", frame, point .. "LEFT", -OVERHANG, 0)
			line:SetPoint(point .. "RIGHT", frame, point, 0, 0)
			K.FadeGradient(line, color[1], color[2], color[3], 0, 0.9)
		else
			line:SetPoint(point .. "LEFT", frame, point, 0, 0)
			line:SetPoint(point .. "RIGHT", frame, point .. "RIGHT", OVERHANG, 0)
			K.FadeGradient(line, color[1], color[2], color[3], 0.9, 0)
		end
	end
end

-- The look, shared by the real alert and the test one. Both have the same parts
-- under the same names. Returns the icon's border holder.
local function Dress(frame)
	for _, key in ipairs({ "blackBg", "RedLineTop", "RedLineBottom" }) do
		if frame[key] then
			frame[key]:SetAlpha(0)
		end
	end

	local shade = K.CreateTextShade(frame, "BACKGROUND", -2)
	shade:SetRegion(frame, OVERHANG, 0)
	shade:SetColor(K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.8)
	shade:Show()
	FadingLine(frame, "TOP", K.Colors.negative)
	FadingLine(frame, "BOTTOM", K.Colors.negative)

	local icon = frame.Icon
	icon:SetTexCoord(ICON_CROP, 1 - ICON_CROP, ICON_CROP, 1 - ICON_CROP)
	local holder = CreateFrame("Frame", nil, frame)
	holder:SetAllPoints(icon)
	holder:SetFrameLevel(frame.Cooldown:GetFrameLevel() + 1)
	K.CreateBorder(holder)
	K.SetBorderColor(K.GetBorder(holder), K.Colors.negative[1], K.Colors.negative[2], K.Colors.negative[3])
	K.StyleCooldownSwipe(frame.Cooldown, 0, 0, 0, 0.65)
	-- The game sets the time again every frame, and asks for the bright edge with it.
	hooksecurefunc(frame.Cooldown, "SetCooldown", function(cooldown)
		cooldown:SetDrawEdge(false)
	end)

	local style = K.FontOutlineStyle()
	K.SetFont(frame.AbilityName, NAME_SIZE, style)
	local color = K.Colors.text
	frame.AbilityName:SetTextColor(color[1], color[2], color[3])

	local number, seconds = frame.TimeLeft.NumberText, frame.TimeLeft.SecondsText
	K.SetFont(number, TIME_SIZE, style)
	K.SetFont(seconds, TIME_SIZE, style)
	color = K.Colors.highlight
	number:SetTextColor(color[1], color[2], color[3])
	color = K.Colors.muted
	seconds:SetTextColor(color[1], color[2], color[3])
	-- The game puts the word at a fixed spot that fits its own font.
	seconds:ClearAllPoints()
	seconds:SetPoint("LEFT", number, "RIGHT", TIME_GAP, 0)
	return holder
end

-- ---------------------------------------------------------------------------
-- Test
-- ---------------------------------------------------------------------------

local test

local function TestUpdate(self)
	local left = self.ends - GetTime()
	if left <= 0 then
		self:Hide()
		return
	end
	self.TimeLeft.NumberText:SetText(format("%.1f", left))
end

local function CreateTest()
	local frame = CreateFrame("Frame", "KKUI_LossOfControlTest", UIParent)
	frame:SetSize(256, 58)
	frame:SetFrameStrata("MEDIUM")
	frame:Hide()

	frame.Icon = frame:CreateTexture(nil, "ARTWORK")
	frame.Icon:SetSize(48, 48)
	frame.Icon:SetTexture(TEST_ICON)
	frame.Cooldown = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
	frame.Cooldown:SetAllPoints(frame.Icon)
	frame.Cooldown:SetHideCountdownNumbers(true)
	frame.AbilityName = frame:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	frame.TimeLeft = CreateFrame("Frame", nil, frame)
	frame.TimeLeft:SetSize(200, 20)
	frame.TimeLeft.NumberText = frame.TimeLeft:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	frame.TimeLeft.NumberText:SetPoint("LEFT")
	frame.TimeLeft.SecondsText = frame.TimeLeft:CreateFontString(nil, "ARTWORK", "GameFontNormalHuge")
	Dress(frame)

	frame.AbilityName:SetText(_G.LOSS_OF_CONTROL_DISPLAY_STUN)
	frame.TimeLeft.SecondsText:SetText(_G.LOSS_OF_CONTROL_SECONDS)
	frame:SetScript("OnUpdate", TestUpdate)
	return frame
end

-- The same layout the game works out for its own frame, from the text width.
local function LayoutTest(frame)
	frame.TimeLeft.NumberText:SetText(format("%.1f", TEST_SECONDS))
	local name = frame.AbilityName:GetStringWidth()
	local time = frame.TimeLeft.NumberText:GetStringWidth() + TIME_GAP + frame.TimeLeft.SecondsText:GetStringWidth()
	local widest = max(name, time)
	local x = (name - widest) / 2 + 27
	frame.AbilityName:ClearAllPoints()
	frame.AbilityName:SetPoint("CENTER", x, 11)
	frame.Icon:ClearAllPoints()
	frame.Icon:SetPoint("CENTER", -(6 + widest) / 2, 0)
	frame.TimeLeft:ClearAllPoints()
	frame.TimeLeft:SetPoint("CENTER", x + (200 - name) / 2, -12)
end

-- Shows the stand-in for a few seconds, or puts it away when it is up.
function Module:Test()
	if test and test:IsShown() then
		test:Hide()
		return
	end
	-- The option may have been switched on a moment ago.
	self:OnEnable()
	local real = _G.LossOfControlFrame
	if not self.styled or not real or real:IsShown() then
		return
	end
	test = test or CreateTest()
	LayoutTest(test)
	test:ClearAllPoints()
	test:SetPoint("CENTER", real, "CENTER")
	test:SetScale(real:GetEffectiveScale() / UIParent:GetEffectiveScale())
	local now = GetTime()
	test.ends = now + TEST_SECONDS
	test.Cooldown:SetCooldown(now, TEST_SECONDS)
	test:Show()
	PlaySound(_G.SOUNDKIT.UI_LOSS_OF_CONTROL_START)
	if not C_CVar.GetCVarBool("lossOfControl") then
		K.Print(L["Loss of Control Alerts are off in the game's own options, so the real one will not show."])
	end
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	local frame = _G.LossOfControlFrame
	if self.styled or not (C.Skins and C.Skins.LossOfControl) or not (frame and frame.Icon and frame.AbilityName and frame.TimeLeft and frame.Cooldown) then
		return
	end
	self.styled = true
	local holder = Dress(frame)

	-- The icon jumps as the alert comes in. Only its picture moves, so the border
	-- waits for it to land.
	if frame.Anim then
		frame.Anim:HookScript("OnPlay", function()
			holder:Hide()
		end)
		local function Land()
			holder:Show()
		end
		frame.Anim:HookScript("OnFinished", Land)
		frame.Anim:HookScript("OnStop", Land)
		frame:HookScript("OnHide", Land)
	end
	-- The real thing always wins over a test.
	frame:HookScript("OnShow", function()
		if test then
			test:Hide()
		end
	end)
end
