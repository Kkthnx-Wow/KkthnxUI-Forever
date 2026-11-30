--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/HoverWatch.lua
	Purpose:
		One shared hover poll, a glide helper and a fixed-rate ticker, so
		features that fade on hover or refresh a readout do not each run their
		own per-frame loop.

		K.NewTicker(frame, interval, fn) runs fn on a looping animation, so a
		readout that refreshes every second costs nothing between refreshes.

		K.WatchHover(test, onChange, onTick) registers a feature. A single ticker
		runs test() ten times a second for every registered feature, calls
		onChange(over) only when the answer flips, and calls onTick() each pass
		for any cheap state the feature keeps current. Polling stays, because
		OnEnter and OnLeave can strand a fade (a frame hidden under the cursor or
		the config opened over it never sends OnLeave), but it is paid once.

		K.NewGlide(apply, speed, start) moves a value toward a target at speed
		units a second and hands each step to apply(value). Its per-frame script
		only exists while the value is moving, so a faded frame at rest costs
		nothing between hover changes. It keeps the value it set, since GetAlpha
		returns a rounded number that never compares equal to targets like 0.25.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local CreateFrame = CreateFrame
local max, min = math.max, math.min

-- ---------------------------------------------------------------------------
-- Ticker
-- ---------------------------------------------------------------------------

-- K.NewTicker(frame, interval, fn) calls fn every interval seconds from a
-- looping animation on frame. The client keeps the time, so no Lua runs between
-- ticks. A throttled OnUpdate gets the same result but runs a call on every
-- rendered frame just to add up the time. Like an OnUpdate, fn only runs while
-- the frame is visible. fn is not called on creation, the caller paints the
-- first value itself.
--
-- A loop started on a frame that was hidden at the time never ticked once the
-- frame came up, which left the range bar stuck on its first colour. So the loop
-- is started again each time the frame is shown, and the visibility check stays
-- in case the client keeps a hidden frame's loop going.
function K.NewTicker(frame, interval, fn)
	local group = frame:CreateAnimationGroup()
	group:SetLooping("REPEAT")
	local wait = group:CreateAnimation("Animation")
	wait:SetDuration(interval)
	group:SetScript("OnLoop", function()
		if frame:IsVisible() then
			fn()
		end
	end)
	-- Stopped and played rather than played only when IsPlaying says it is not, so
	-- a loop the client still counts as playing but has stalled starts too.
	local function Start()
		group:Stop()
		group:Play()
	end
	-- OnShow also fires when a hidden parent is shown, which is how the quest
	-- button's ticker frame comes up.
	frame:HookScript("OnShow", Start)
	Start()
	return group
end

-- ---------------------------------------------------------------------------
-- Hover watch
-- ---------------------------------------------------------------------------

local INTERVAL = 0.1

local watchers = {}
local driver = CreateFrame("Frame")

local function Poll()
	for i = 1, #watchers do
		local watcher = watchers[i]
		local over = watcher.test() and true or false
		if over ~= watcher.over then
			watcher.over = over
			watcher.onChange(over)
		end
		if watcher.onTick then
			watcher.onTick()
		end
	end
end

-- Started by the first registration, so nothing runs until a feature asks.
local ticker

-- Registers a hover test. The first answer is applied at once, so a feature
-- starts in the right state without waiting for the first poll.
function K.WatchHover(test, onChange, onTick)
	local watcher = { test = test, onChange = onChange, onTick = onTick }
	watcher.over = test() and true or false
	onChange(watcher.over)
	if onTick then
		onTick()
	end
	watchers[#watchers + 1] = watcher
	if not ticker then
		ticker = K.NewTicker(driver, INTERVAL, Poll)
	end
	return watcher
end

-- ---------------------------------------------------------------------------
-- Glide
-- ---------------------------------------------------------------------------

local Glide = {}
Glide.__index = Glide

local function Step(frame, delta)
	local glide = frame.glide
	local current, target = glide.current, glide.target
	local move = glide.speed * delta
	if current < target then
		current = min(target, current + move)
	else
		current = max(target, current - move)
	end
	glide.current = current
	glide.apply(current)
	if current == target then
		frame:SetScript("OnUpdate", nil)
	end
end

-- Aim at a new value. Starts the per-frame step only when there is a distance
-- to cover.
function Glide:SetTarget(target)
	self.target = target
	if self.current ~= target then
		self.frame:SetScript("OnUpdate", Step)
	end
end

-- Jump straight to a value, as for a frame that must not be seen mid fade.
function Glide:Snap(value)
	self.current, self.target = value, value
	self.frame:SetScript("OnUpdate", nil)
	self.apply(value)
end

function K.NewGlide(apply, speed, start)
	local glide = setmetatable({ apply = apply, speed = speed, current = start, target = start }, Glide)
	glide.frame = CreateFrame("Frame")
	glide.frame.glide = glide
	return glide
end
