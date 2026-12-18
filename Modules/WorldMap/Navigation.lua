--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/Navigation.lua
	Purpose:
		The on-screen marker for a tracked waypoint, quest or corpse, with its
		distance, an arrow at the screen edge while it is out of view, and the
		time to get there.

		Forever places the game's navigation frame but its state stays Invalid,
		and Blizzard's SuperTrackedFrame draws an Invalid target at alpha 0, so a
		/way waypoint showed on the map and nowhere in the world. Our marker
		follows that same navigation frame, which is only read, and shows only
		while Blizzard's own is hidden, so the two never double up if a later
		client draws it again.

		The arrival time comes from how fast the distance drops, not from your run
		speed, so walking at an angle, flying or riding a boat all give a fair
		estimate. Nothing shows while you stand still or move away. It sits under
		whichever distance is showing, ours or the game's.

		Everything runs only while the game has a navigation target.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("WorldMap")

local _G = _G
local atan2 = math.atan2
local floor = math.floor
local format = string.format
local pi = math.pi
local sqrt = math.sqrt
local CreateFrame = CreateFrame
local C_Navigation = C_Navigation
local C_SuperTrack = C_SuperTrack
local UIParent = UIParent

-- Seconds between arrival estimates. Short enough to feel live, long enough
-- that one jittery distance reading does not swing the number.
local TICK = 0.5
-- Weight of the newest speed sample in the running average.
local SMOOTHING = 0.3
-- Slower than this (yards per second) reads as standing still.
local MIN_SPEED = 1
-- Closer than this the game is about to say you arrived, so stay quiet.
local MIN_DISTANCE = 5
-- A distance jump bigger than this in one tick is a new target or a teleport,
-- not movement, so the average starts over.
local MAX_JUMP = 300
-- The edge the marker rides while the target is out of view, as a share of the
-- screen's width and height around its centre.
local EDGE_X, EDGE_Y = 0.42, 0.36
-- How far from the icon's centre the edge arrow sits.
local ARROW_OFFSET = 30

-- The game's own icon for each kind of target, the user waypoint pin by default.
local ICONS = {}

local driver, marker, label
local navFrame
local lastDistance, speed, shownDistance
local tickElapsed = 0
-- The frame the marker is pinned to while its target is on screen. The anchor
-- follows by itself, so it is only set again after the marker has been clamped.
local pinnedTo

local function FormatTime(seconds)
	seconds = floor(seconds + 0.5)
	local hours = floor(seconds / 3600)
	local minutes = floor(seconds / 60) % 60
	local secs = seconds % 60
	if hours > 0 then
		return format("%d:%02d:%02d", hours, minutes, secs)
	end
	return format("%d:%02d", minutes, secs)
end

local function ResetSpeed()
	lastDistance, speed = nil, nil
	if label then
		label:Hide()
	end
end

-- True while Blizzard's own marker is on screen.
local function BlizzardShowing()
	local frame = _G.SuperTrackedFrame
	if not (frame and frame:IsShown()) then
		return false
	end
	-- Alpha can be secret on a frame with a secret alpha aspect.
	local alpha = frame:GetAlpha()
	return not K.IsSecret(alpha) and alpha > 0.05
end

-- ---------------------------------------------------------------------------
-- Marker
-- ---------------------------------------------------------------------------

local function UpdateIcon()
	if not marker then
		return
	end
	local kind = C_SuperTrack and C_SuperTrack.GetHighestPrioritySuperTrackingType and C_SuperTrack.GetHighestPrioritySuperTrackingType()
	marker.Icon:SetAtlas(ICONS[kind] or "Waypoint-MapPin-Tracked", true)
end

-- Pin the marker to the target, or to the screen edge toward it.
local function PlaceMarker()
	local navX, navY = navFrame:GetCenter()
	if not navX then
		return false
	end
	local clamped = C_Navigation.WasClampedToScreen()
	if not clamped then
		if pinnedTo ~= navFrame then
			pinnedTo = navFrame
			marker:ClearAllPoints()
			marker:SetPoint("CENTER", navFrame, "CENTER")
			marker.Arrow:Hide()
		end
		return false
	end
	pinnedTo = nil
	marker:ClearAllPoints()
	-- Into UIParent space, measured from the screen centre.
	local ratio = navFrame:GetEffectiveScale() / UIParent:GetEffectiveScale()
	local centerX, centerY = UIParent:GetCenter()
	local dx, dy = navX * ratio - centerX, navY * ratio - centerY
	local a, b = UIParent:GetWidth() * EDGE_X, UIParent:GetHeight() * EDGE_Y
	local length = sqrt((dx * dx) / (a * a) + (dy * dy) / (b * b))
	if length > 0 then
		dx, dy = dx / length, dy / length
	end
	marker:SetPoint("CENTER", UIParent, "CENTER", dx, dy)
	-- The arrow art points up, so turn it from up to the target's direction.
	local angle = atan2(dy, dx)
	marker.Arrow:SetRotation(angle - pi / 2)
	marker.Arrow:ClearAllPoints()
	marker.Arrow:SetPoint("CENTER", marker.Icon, "CENTER", ARROW_OFFSET * math.cos(angle), ARROW_OFFSET * math.sin(angle))
	marker.Arrow:Show()
	return true
end

local function UpdateDistance(clamped)
	local text = marker.Distance
	if clamped then
		text:Hide()
		return
	end
	-- Since build 71309 this returns nothing while the player's position is
	-- hidden, and Blizzard hides its own distance then. Reading 0 yds would lie.
	local distance = C_Navigation.GetDistance()
	if not distance then
		shownDistance = nil
		text:Hide()
		return
	end
	distance = floor(distance + 0.5)
	if distance ~= shownDistance then
		shownDistance = distance
		local range = _G.IN_GAME_NAVIGATION_RANGE or "%s yds"
		text:SetText(format(range, K.ShortValue(distance)))
	end
	text:Show()
end

-- ---------------------------------------------------------------------------
-- Arrival time
-- ---------------------------------------------------------------------------

-- The distance text the arrival time sits under right now, or nil.
local function ShownDistanceText()
	if marker and marker:IsShown() and marker.Distance:IsShown() then
		return marker.Distance
	end
	local frame = _G.SuperTrackedFrame
	local text = frame and frame.DistanceText
	if text and text:IsShown() and BlizzardShowing() then
		return text
	end
end

local function TickArrival()
	local anchor = ShownDistanceText()
	if not anchor then
		ResetSpeed()
		return
	end
	if label.anchor ~= anchor then
		label.anchor = anchor
		label:SetParent(anchor:GetParent())
		label:ClearAllPoints()
		-- A small gap under the distance, so the two lines do not crowd.
		label:SetPoint("TOP", anchor, "BOTTOM", 0, -2)
	end

	local distance = C_Navigation.GetDistance()
	if not distance then
		ResetSpeed()
		return
	end
	if lastDistance then
		local change = lastDistance - distance
		if change > MAX_JUMP or change < -MAX_JUMP then
			speed = nil
		else
			local sample = change / tickElapsed
			speed = speed and (speed + (sample - speed) * SMOOTHING) or sample
		end
	end
	lastDistance = distance

	if speed and speed >= MIN_SPEED and distance > MIN_DISTANCE then
		label:SetFormattedText(L["%s eta"], FormatTime(distance / speed))
		label:Show()
	else
		label:Hide()
	end
end

-- ---------------------------------------------------------------------------
-- Driver
-- ---------------------------------------------------------------------------

-- Whether the game still tracks anything. Removing a waypoint on Forever leaves the
-- navigation frame in place with no destroyed event, so the marker stayed on
-- screen reading 0 yds. This is the check that it still has a target.
local function IsTracking()
	if C_SuperTrack and C_SuperTrack.IsSuperTrackingAnything then
		return C_SuperTrack.IsSuperTrackingAnything()
	end
	return true
end

local Stop

local function OnUpdate(_, elapsed)
	if not navFrame then
		return
	end
	-- Without the marker nothing here moves every frame. The arrival time and
	-- the tracking check only need the half second tick, so the whole handler
	-- waits for it.
	if not marker then
		tickElapsed = tickElapsed + elapsed
		if tickElapsed < TICK then
			return
		end
		if not IsTracking() then
			Stop()
			return
		end
		if label then
			TickArrival()
		end
		tickElapsed = 0
		return
	end
	if not IsTracking() then
		-- Sleep until the next target. SUPER_TRACKING_CHANGED wakes it again.
		Stop()
		return
	end
	if marker then
		if BlizzardShowing() then
			marker:Hide()
		else
			marker:Show()
			UpdateDistance(PlaceMarker())
		end
	end
	if label then
		tickElapsed = tickElapsed + elapsed
		if tickElapsed >= TICK then
			TickArrival()
			tickElapsed = 0
		end
	end
end

local function Start()
	navFrame = C_Navigation.GetFrame()
	ResetSpeed()
	shownDistance = nil
	tickElapsed = 0
	UpdateIcon()
	driver:SetScript("OnUpdate", navFrame and OnUpdate or nil)
end

function Stop()
	navFrame = nil
	driver:SetScript("OnUpdate", nil)
	ResetSpeed()
	if marker then
		marker:Hide()
	end
end

local function OnEvent(_, event)
	if event == "NAVIGATION_FRAME_CREATED" then
		Start()
	elseif event == "NAVIGATION_FRAME_DESTROYED" then
		Stop()
	elseif event == "SUPER_TRACKING_CHANGED" then
		-- A new target makes the old speed meaningless, and may change the icon.
		ResetSpeed()
		shownDistance = nil
		UpdateIcon()
		-- The game may hand out a fresh navigation frame for the new target.
		if not navFrame and C_Navigation.GetFrame() then
			Start()
		end
	end
end

local function CreateMarker()
	marker = CreateFrame("Frame", "KKUI_NavigationMarker", UIParent)
	marker:SetFrameStrata("BACKGROUND")
	marker:SetSize(100, 100)
	marker:EnableMouse(false)
	marker:Hide()

	local icon = marker:CreateTexture(nil, "ARTWORK")
	icon:SetPoint("CENTER")
	marker.Icon = icon

	local arrow = marker:CreateTexture(nil, "ARTWORK")
	arrow:SetAtlas("Navigation-Tracked-Arrow", true)
	arrow:Hide()
	marker.Arrow = arrow

	local distance = marker:CreateFontString(nil, "ARTWORK", "GameFontNormal")
	distance:SetPoint("TOP", icon, "BOTTOM", 0, -8)
	marker.Distance = distance
end

function Module:SetupNavigation()
	local wantMarker, wantArrival = C.WorldMap.NavMarker, C.WorldMap.ArrivalTime
	if not (wantMarker or wantArrival) then
		return
	end
	if not (C_Navigation and C_Navigation.GetDistance and C_Navigation.GetFrame and C_Navigation.WasClampedToScreen) then
		return
	end

	local types = Enum.SuperTrackingType
	if types then
		ICONS[types.Quest] = "Navigation-Tracked-Icon"
		ICONS[types.UserWaypoint] = "Waypoint-MapPin-Tracked"
		ICONS[types.Content] = "Waypoint-MapPin-Tracked"
		ICONS[types.Corpse] = "Navigation-Tombstone-Icon"
	end

	if wantMarker then
		CreateMarker()
	end
	if wantArrival then
		label = UIParent:CreateFontString(nil, "ARTWORK", "GameFontNormal")
		label:SetTextColor(0.85, 0.85, 0.85)
		label:Hide()
	end

	driver = CreateFrame("Frame")
	driver:RegisterEvent("NAVIGATION_FRAME_CREATED")
	driver:RegisterEvent("NAVIGATION_FRAME_DESTROYED")
	driver:RegisterEvent("SUPER_TRACKING_CHANGED")
	driver:SetScript("OnEvent", OnEvent)

	-- Already tracking something when we load, as after a /reload.
	if C_Navigation.GetFrame() then
		Start()
	end
end
