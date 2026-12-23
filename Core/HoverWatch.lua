--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Core/HoverWatch.lua
	Purpose:
		One shared hover poll, a glide helper and a fixed-rate ticker, so features
		that fade on hover or refresh a readout need no per-frame loop of their own.

		K.WatchHover(test, onChange, onTick) runs test() ten times a second, calls
		onChange(over) when the answer flips, and onTick() on each pass. It polls
		because a frame hidden or covered under the cursor never sends OnLeave.

		K.NewGlide(apply, speed, start) moves a value toward a target at speed
		units a second and hands each step to apply(value). It keeps the value it
		set, since GetAlpha returns a rounded number that never compares equal to
		targets like 0.25.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local CreateFrame = CreateFrame
local max, min = math.max, math.min

-- Ticker

-- Calls fn every interval seconds from a looping animation on frame. The client
-- keeps the time, where a throttled OnUpdate runs Lua on every rendered frame.
-- fn only runs while the frame is visible, and not on creation: the caller
-- paints the first value itself.
-- A loop started on a hidden frame never ticks once the frame comes up, so it
-- is started again on each show. The visibility check stays in case the client
-- keeps a hidden frame's loop going.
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
	-- Stopped first, so a loop the client counts as playing but has stalled
	-- starts too.
	local function Start()
		group:Stop()
		group:Play()
	end
	-- OnShow also fires when a hidden parent is shown.
	frame:HookScript("OnShow", Start)
	Start()
	return group
end

-- Hover watch

local INTERVAL = 0.1

local watchers = {}
local driver = CreateFrame("Frame")

local function Check(watcher)
	local over = watcher.test() and true or false
	if over ~= watcher.over then
		watcher.over = over
		watcher.onChange(over)
	end
	if watcher.onTick then
		watcher.onTick()
	end
end

-- Each on its own, so an error in one feature does not stop the others.
local function Poll()
	for i = 1, #watchers do
		K.SafeCall(Check, watchers[i])
	end
end

-- Started by the first registration, so nothing runs until a feature asks.
local ticker

-- The first answer is applied at once, so a feature starts in the right state
-- without waiting for the first poll.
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

-- Glide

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

-- The per-frame step only runs while there is a distance to cover.
function Glide:SetTarget(target)
	self.target = target
	if self.current ~= target then
		self.frame:SetScript("OnUpdate", Step)
	end
end

-- For a frame that must not be seen mid fade.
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
