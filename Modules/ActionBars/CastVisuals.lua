--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/ActionBars/CastVisuals.lua
	Purpose:
		Show a cast on the button it came from, the way the game's own buttons
		do. A gold fill rises while the spell casts and drains while it
		channels, a short flash marks a finished cast, a red one an interrupt, and
		a ground targeted spell pulses while it waits for its target.

		LibActionButtonKit says which buttons and hands over the client's
		duration object for the cast. The fill is a status bar playing that
		duration itself, and the flashes and pulse are animation groups, so
		nothing runs in Lua while a cast is on screen.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("ActionBars")

local CreateFrame = CreateFrame
local Enum = Enum

local WHITE = "Interface\\Buttons\\WHITE8X8"
local FILL_ALPHA = 0.35
local INTERPOLATION = Enum.StatusBarInterpolation and Enum.StatusBarInterpolation.Immediate or 0
local ELAPSED = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.ElapsedTime or 0
local REMAINING = Enum.StatusBarTimerDirection and Enum.StatusBarTimerDirection.RemainingTime or 1

-- button -> its visuals, built the first time that button casts.
local visuals = setmetatable({}, { __mode = "k" })

local function Fade(texture, from, to, duration)
	local group = texture:CreateAnimationGroup()
	local alpha = group:CreateAnimation("Alpha")
	alpha:SetFromAlpha(from)
	alpha:SetToAlpha(to)
	alpha:SetDuration(duration)
	return group
end

local function Build(button)
	local gold = K.Colors.gold
	-- On the button itself, so the cooldown swipe and the text, both on child
	-- frames above it, still draw over the fill.
	local holder = CreateFrame("Frame", nil, button)
	holder:SetAllPoints(button.icon)

	local fill = CreateFrame("StatusBar", nil, holder)
	fill:SetAllPoints()
	fill:SetStatusBarTexture(WHITE)
	fill:SetStatusBarColor(gold[1], gold[2], gold[3], FILL_ALPHA)
	fill:SetOrientation("VERTICAL")
	fill:SetMinMaxValues(0, 1)
	fill:Hide()

	local flash = holder:CreateTexture(nil, "ARTWORK")
	flash:SetAllPoints()
	flash:SetTexture(WHITE)
	flash:SetAlpha(0)
	local flashAnim = Fade(flash, 0.6, 0, 0.35)
	flashAnim:SetScript("OnFinished", function()
		flash:SetAlpha(0)
	end)

	local reticle = holder:CreateTexture(nil, "ARTWORK", nil, 1)
	reticle:SetAllPoints()
	reticle:SetTexture(WHITE)
	reticle:SetVertexColor(gold[1], gold[2], gold[3])
	reticle:Hide()
	local pulse = Fade(reticle, 0.1, 0.45, 0.5)
	pulse:SetLooping("BOUNCE")

	local v = { fill = fill, flash = flash, flashAnim = flashAnim, reticle = reticle, pulse = pulse }
	visuals[button] = v
	return v
end

local function Flash(v, color)
	v.flash:SetVertexColor(color[1], color[2], color[3])
	v.flashAnim:Stop()
	v.flashAnim:Play()
end

local function OnCastStarted(_, button, kind, duration)
	local v = visuals[button] or Build(button)
	v.flashAnim:Stop()
	v.flash:SetAlpha(0)
	-- Without a duration object there is nothing to play, so no fill rather
	-- than a guessed one.
	if duration and v.fill.SetTimerDuration then
		v.fill:SetTimerDuration(duration, INTERPOLATION, kind == "channel" and REMAINING or ELAPSED)
		v.fill:Show()
	else
		v.fill:Hide()
	end
end

local function OnCastStopped(_, button, finished)
	local v = visuals[button]
	if not v then
		return
	end
	v.fill:Hide()
	if finished then
		Flash(v, K.Colors.gold)
	end
end

local function OnCastInterrupted(_, button)
	local v = visuals[button] or Build(button)
	v.fill:Hide()
	Flash(v, K.Colors.ember)
end

local function OnReticleShown(_, button)
	local v = visuals[button] or Build(button)
	v.reticle:Show()
	v.pulse:Play()
end

local function OnReticleHidden(_, button)
	local v = visuals[button]
	if v then
		v.pulse:Stop()
		v.reticle:Hide()
	end
end

function Module:SetupCastVisuals()
	if not C.ActionBar.CastVisuals then
		return
	end
	local kit = self.Kit
	kit.RegisterCallback(self, "CastStarted", OnCastStarted)
	kit.RegisterCallback(self, "CastStopped", OnCastStopped)
	kit.RegisterCallback(self, "CastInterrupted", OnCastInterrupted)
	kit.RegisterCallback(self, "ReticleShown", OnReticleShown)
	kit.RegisterCallback(self, "ReticleHidden", OnReticleHidden)
end
