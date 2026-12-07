--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Skins/MirrorTimers.lua
	Purpose:
		Restyle the game's breath, fatigue and feign death bars to match the rest
		of the UI: our bar texture, background and border, a colour per timer,
		the label on the left of the bar and the seconds left on the right. The
		battleground and arena start countdown bar gets the same look.

		The bars stay Blizzard's own. The container is an Edit Mode system, so it
		is left where Edit Mode puts it and is never moved from here, and all the
		state this skin keeps lives in local tables, not on Blizzard's frames.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("MirrorTimers")

local _G = _G
local ipairs = ipairs
local floor = math.floor
local format = string.format
local hooksecurefunc = hooksecurefunc

local BAR_HEIGHT = 16

-- The client draws these timers with its castbar art, the standard gold fill for
-- fatigue and release, the channel green for Feign Death and a light blue for
-- breath. Ours follow that, using the shared cast colours.
local COLORS = {
	BREATH = { 0.25, 0.6, 1 },
	EXHAUSTION = K.CastColors.cast,
	FEIGNDEATH = K.CastColors.channel,
	DEATH = K.CastColors.cast,
}
local FALLBACK = K.CastColors.noInterrupt

local styled = {}
local timeTexts = {}
-- The last whole second shown per bar. Blizzard updates the value every frame,
-- so the text is only rewritten when the second changes.
local shownSecond = {}

-- Our texture and the timer's colour, after Blizzard's Setup has put its own
-- castbar art back.
local function Restyle(frame)
	local bar = frame.StatusBar
	if not bar then
		return
	end
	bar:SetStatusBarTexture(K.GetTexture(C.Unitframe.Texture))
	local color = COLORS[frame.timer] or FALLBACK
	bar:SetStatusBarColor(color[1], color[2], color[3])
end

local function UpdateTime(frame)
	local text = timeTexts[frame]
	local bar = frame.StatusBar
	if not text or not bar then
		return
	end
	local value = bar:GetValue()
	local second = (value and value > 0) and floor(value + 0.5) or false
	if shownSecond[frame] == second then
		return
	end
	shownSecond[frame] = second
	text:SetText(second and format("%d", second) or "")
end

local function Style(frame)
	if styled[frame] or not frame.StatusBar then
		return
	end
	styled[frame] = true
	local bar = frame.StatusBar

	-- The castbar box, frame and the text plate under the bar.
	for _, region in ipairs({ frame:GetRegions() }) do
		if region:IsObjectType("Texture") then
			region:SetAlpha(0)
		end
	end

	-- The label sits inside the bar, so the frame only needs the bar's own height.
	bar:ClearAllPoints()
	bar:SetPoint("TOP", frame, "TOP", 0, -2)
	bar:SetHeight(BAR_HEIGHT)
	frame:SetHeight(BAR_HEIGHT + 6)
	-- Made here and not with K.CreateBackground, which keeps a key on the frame,
	-- and the border is told to keep off it too.
	local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.DisablePixelSnap(bg)
	K.CreateBorder(bar, nil, nil, true)

	local label = frame.Text
	if label then
		label:ClearAllPoints()
		label:SetPoint("LEFT", bar, "LEFT", 4, 0)
		label:SetPoint("RIGHT", bar, "RIGHT", -30, 0)
		label:SetJustifyH("LEFT")
		label:SetParent(bar)
		label:SetDrawLayer("OVERLAY", 7)
		K.SetFont(label, 11, K.FontOutlineStyle())
	end

	local time = bar:CreateFontString(nil, "OVERLAY")
	K.SetFont(time, 11, K.FontOutlineStyle())
	time:SetPoint("RIGHT", bar, "RIGHT", -4, 0)
	time:SetJustifyH("RIGHT")
	timeTexts[frame] = time

	hooksecurefunc(frame, "Setup", Restyle)
	hooksecurefunc(frame, "UpdateStatusBarValue", UpdateTime)
	Restyle(frame)
	UpdateTime(frame)
end

-- The battleground and arena start countdown (TimerTracker). Blizzard builds a
-- bar only when a countdown starts and reuses it after, so each new one is
-- styled from a post hook. Only the bar's own art is touched, its position,
-- fades and the big numbers stay Blizzard's.
local function StyleStartTimer(timer)
	local bar = timer and timer.bar
	if not bar or styled[timer] then
		return
	end
	styled[timer] = true

	bar:SetStatusBarTexture(K.GetTexture(C.Unitframe.Texture))
	local color = K.CastColors.cast
	bar:SetStatusBarColor(color[1], color[2], color[3])
	-- The black plate and the castbar frame. The fill is kept.
	local fill = bar:GetStatusBarTexture()
	for _, region in ipairs({ bar:GetRegions() }) do
		if region ~= fill and region:IsObjectType("Texture") then
			region:SetAlpha(0)
		end
	end

	-- Made here and not with K.CreateBackground, which keeps a key on the frame.
	local bg = bar:CreateTexture(nil, "BACKGROUND", nil, -8)
	bg:SetAllPoints()
	bg:SetColorTexture(K.Colors.bg[1], K.Colors.bg[2], K.Colors.bg[3], 0.9)
	K.DisablePixelSnap(bg)
	K.CreateBorder(bar, nil, nil, true)

	if bar.timeText then
		K.SetFont(bar.timeText, 11, K.FontOutlineStyle())
	end
end

local function StyleStartTimers(tracker)
	local list = tracker and tracker.timerList
	if not list then
		return
	end
	for _, timer in ipairs(list) do
		StyleStartTimer(timer)
	end
end

function Module:OnEnable()
	if not (C.Skins and C.Skins.MirrorTimers) then
		return
	end
	local container = _G.MirrorTimerContainer
	if container and container.mirrorTimers then
		for _, frame in ipairs(container.mirrorTimers) do
			Style(frame)
		end
	end

	if _G.TimerTracker and _G.TimerTracker_StartTimerOfType then
		StyleStartTimers(_G.TimerTracker)
		hooksecurefunc("TimerTracker_StartTimerOfType", StyleStartTimers)
	end
end
