--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/BreathWarning.lua
	Purpose:
		Warn before drowning or dying of fatigue. While the breath or fatigue timer
		is draining and has less than the chosen number of seconds left, a pulsing
		countdown sits in the middle of the screen, with the raid warning sound when
		it first appears and again at the last five seconds.

		Driven by the game's mirror timer events. The countdown is read on a short
		ticker that only exists while one of those timers is draining, so nothing
		runs on dry land. A timer that starts filling back up (you surfaced, or
		walked back from the deep sea) drops the warning at once.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local ceil = math.ceil
local format = string.format
local next = next
local pairs = pairs
local type = type
local wipe = wipe
local GetMirrorTimerInfo = GetMirrorTimerInfo
local GetMirrorTimerProgress = GetMirrorTimerProgress
local PlaySound = PlaySound
local C_Timer = C_Timer

-- Blizzard's mirror timer frame reads three slots the same way.
local MIRROR_TIMERS = 3

-- The timers worth a warning. Feign Death also uses a mirror timer, but running
-- out of it is harmless.
local WATCHED = {
	BREATH = true,
	EXHAUSTION = true,
}

local TICK = 0.2
local LAST_CALL = 5

local alert
local ticker
-- Per timer: the progress read last tick, and which sounds have played.
local state = {}

local function Label(timer, seconds)
	if timer == "BREATH" then
		return format(L["Breath %ds"], seconds)
	end
	return format(L["Fatigue %ds"], seconds)
end

local function StopTicker()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
end

local function Tick()
	local threshold = (C.QoL.BreathWarningSeconds or 15) * 1000
	local worstTimer, worstLeft
	for timer, info in pairs(state) do
		local left = GetMirrorTimerProgress(timer)
		if type(left) ~= "number" or (info.last and left > info.last) then
			-- Gone, or filling back up.
			state[timer] = nil
		else
			info.last = left
			if left <= threshold and (not worstLeft or left < worstLeft) then
				worstTimer, worstLeft = timer, left
			end
		end
	end

	if not next(state) then
		StopTicker()
	end

	if not worstTimer then
		alert:Clear()
		return
	end

	local info = state[worstTimer]
	local seconds = ceil(worstLeft / 1000)
	if not info.warned then
		info.warned = true
		PlaySound(SOUNDKIT.RAID_WARNING, "Master")
	elseif seconds <= LAST_CALL and not info.lastCall then
		info.lastCall = true
		PlaySound(SOUNDKIT.RAID_WARNING, "Master")
	end
	-- Pulse restarts the animation, so it is only called when the text changes.
	if info.shown ~= seconds then
		info.shown = seconds
		alert:Pulse(Label(worstTimer, seconds), 1, 0.27, 0.27)
	end
end

local function Watch(timer, value, scale, paused)
	-- A negative scale drains, a positive one fills. A paused timer is not
	-- running down.
	if scale and scale < 0 and not (paused and paused ~= 0) then
		if not state[timer] then
			-- Progress can read 0 in the same frame the timer starts, which looked
			-- like a nearly empty bar and then like one filling back up. Start
			-- from the value the game handed over and let the ticker do the
			-- first read, as the default breath bar does.
			state[timer] = { last = type(value) == "number" and value or nil }
		end
		if not ticker then
			ticker = C_Timer.NewTicker(TICK, Tick)
		end
	else
		state[timer] = nil
		Tick()
	end
end

-- A reload or zone change while under water starts the event chain again
-- without a fresh MIRROR_TIMER_START, so the running timers are read here.
local function ReadRunning()
	for i = 1, MIRROR_TIMERS do
		local timer, value, _, scale, paused = GetMirrorTimerInfo(i)
		if timer and WATCHED[timer] then
			Watch(timer, value, scale, paused)
		end
	end
end

local function OnEvent(_, event, timer, ...)
	if not WATCHED[timer] then
		return
	end
	if event == "MIRROR_TIMER_START" then
		local value, _, scale, paused = ...
		Watch(timer, value, scale, paused)
	elseif event == "MIRROR_TIMER_PAUSE" then
		local paused = ...
		if paused and paused ~= 0 then
			state[timer] = nil
			Tick()
		else
			-- Running again. The pause event carries no scale, so read it.
			ReadRunning()
		end
	else
		state[timer] = nil
		Tick()
	end
end

function Module:SetupBreathWarning()
	alert = self:RegisterAlert("BreathAlert", L["Breath Warning"], "CENTER", 200)
	self:RegisterEvent("MIRROR_TIMER_START", OnEvent)
	self:RegisterEvent("MIRROR_TIMER_PAUSE", OnEvent)
	self:RegisterEvent("MIRROR_TIMER_STOP", OnEvent)
	ReadRunning()
end

function Module:StopBreathWarning()
	StopTicker()
	wipe(state)
	alert:Clear()
end
