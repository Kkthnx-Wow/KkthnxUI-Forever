--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Core.lua
	Purpose:
		A square, bordered minimap. Owns the frame setup (mover, border, square
		mask), the Blizzard clutter cleanup, and mouse wheel zoom, then hands off
		to the sibling files for the datatexts, right-click menu, and button
		collector. Written flavor aware so it degrades gracefully where some frames
		do not exist.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("Minimap")

local _G = _G
local CreateFrame = CreateFrame
local GetCVar = GetCVar
local SetCVar = SetCVar
local IsControlKeyDown = IsControlKeyDown
local IsShiftKeyDown = IsShiftKeyDown
local InCombatLockdown = InCombatLockdown
local tonumber = tonumber

local Minimap = _G.Minimap

-- Addons that put buttons or pins on the map ask this global for its shape. The
-- shape is set at login and stays until a reload, like the mask. With our map
-- off, another addon's answer is passed on.
local mapShape
local settled = false
local otherShape = _G.GetMinimapShape

function _G.GetMinimapShape()
	if mapShape then
		return mapShape
	end
	if not settled and C.Minimap.Enable then
		return C.Minimap.Square and "SQUARE" or "ROUND"
	end
	return otherShape and otherShape() or "ROUND"
end

-- Reparent a frame offscreen only if it exists on this client. A hidden parent
-- keeps it gone even when Blizzard tries to re-show it.
local function Banish(frame)
	if not frame then
		return
	end
	frame:SetParent(K.HiddenParent)
	if frame.UnregisterAllEvents then
		frame:UnregisterAllEvents()
	end
end

-- Pin down every leftover Blizzard piece, we render our own location and time.
local function HideBlizzardBits()
	-- The calendar button is hidden but keeps its events: it writes the reminder
	-- of a calendar event to the chat.
	if _G.GameTimeFrame then
		_G.GameTimeFrame:SetParent(K.HiddenParent)
	end
	Banish(_G.TimeManagerClockButton) -- clock
	Banish(_G.MinimapCompassTexture)
	-- The rotated-map ring, shown by Blizzard's UpdateMinimapConfig.
	Banish(_G.MinimapCompassTextureUnderlay)
	-- The addon compartment is hidden but keeps its events: it builds its list of
	-- addons on PLAYER_ENTERING_WORLD, and our right-click menu offers that list.
	if _G.AddonCompartmentFrame then
		_G.AddonCompartmentFrame:SetParent(K.HiddenParent)
	end
	-- Retail hangs the zoom buttons off the map itself. The old MinimapZoomIn and
	-- MinimapZoomOut globals are gone, so banishing those did nothing.
	Banish(Minimap.ZoomIn)
	Banish(Minimap.ZoomOut)

	local cluster = _G.MinimapCluster
	if cluster then
		Banish(cluster.ZoneTextButton)
		-- WoW Forever adds a day and night cycle badge (a sun or moon in a round frame)
		-- on the map corner. It sits on top of our border, so it goes with the rest.
		Banish(cluster.DielFrame)
		cluster:EnableMouse(false)
		-- Keep the tracking button around for its menu logic but take it off the
		-- map. We drive tracking from our own right-click menu instead.
		if cluster.Tracking then
			cluster.Tracking:SetScale(0.0001)
			cluster.Tracking:SetAlpha(0)
			cluster.Tracking:EnableMouse(false)
		end
	end
	-- Kill the archaeology and quest "blob" rings Blizzard paints over the map.
	if Minimap.SetArchBlobRingScalar then
		Minimap:SetArchBlobRingScalar(0)
	end
	if Minimap.SetQuestBlobRingScalar then
		Minimap:SetQuestBlobRingScalar(0)
	end
	if Minimap.SetQuestBlobRingAlpha then
		Minimap:SetQuestBlobRingAlpha(0)
	end
	if Minimap.SetArchBlobRingAlpha then
		Minimap:SetArchBlobRingAlpha(0)
	end
end

-- The LFG/queue eye floats at a stock spot off the minimap. Pin it to the
-- bottom-right corner and hold it there (the client re-anchors it as queues come
-- and go), and point its status popup off the button so it opens cleanly.
local function TidyQueueStatus()
	local button = _G.QueueStatusButton
	if not button then
		return
	end
	button:SetParent(Minimap)
	-- The re-entry guard is a local, nothing is written onto Blizzard's frame.
	local anchoring = false
	local function reanchor()
		if anchoring then
			return
		end
		anchoring = true
		button:ClearAllPoints()
		button:SetPoint("BOTTOMRIGHT", Minimap, "BOTTOMRIGHT", -4, 4)
		button:SetScale(0.55)
		anchoring = false
	end
	reanchor()
	hooksecurefunc(button, "SetPoint", reanchor)

	-- The client re-anchors the popup from QueueStatusFrameMixin:UpdatePosition, which
	-- the micro menu container calls on every layout pass, and again each time the
	-- button is hovered, so a one time anchor is lost. Re-apply after both.
	local popup = _G.QueueStatusFrame
	if popup then
		local pinning
		local function PinPopup()
			if pinning then
				return
			end
			pinning = true
			popup:ClearAllPoints()
			popup:SetPoint("BOTTOMRIGHT", button, "TOPRIGHT", 0, 4)
			pinning = false
		end
		PinPopup()
		if popup.UpdatePosition then
			hooksecurefunc(popup, "UpdatePosition", PinPopup)
		end
		button:HookScript("OnEnter", PinPopup)
	end
end

-- The instance difficulty flag and the mail indicator both hang off
-- MinimapCluster, which we hide most of, so out of the box they sit against the
-- stock border rather than our square map.
--
-- Blizzard re-anchors both from two places, MinimapCluster:SetHeaderUnderneath
-- flips them when the header moves, and the global MiniMapIndicatorFrame_UpdatePosition
-- re-points the indicator frame whenever the tracking button shows or hides. So
-- pinning once is not enough, both re-anchor paths get a hook.
function Module:TidyIndicators()
	local cluster = _G.MinimapCluster
	if not cluster then
		return
	end

	-- Difficulty flag, top right of the map.
	local difficulty = cluster.InstanceDifficulty
	if difficulty then
		local anchoring = false
		local function PinDifficulty()
			if anchoring then
				return
			end
			anchoring = true
			difficulty:ClearAllPoints()
			difficulty:SetPoint("TOPRIGHT", Minimap, "TOPRIGHT", 2, 2)
			anchoring = false
		end
		PinDifficulty()
		hooksecurefunc(difficulty, "SetPoint", PinDifficulty)
		self.PinDifficulty = PinDifficulty
	end

	-- Mail (and the crafting order indicator beside it) sit just above the clock,
	-- falling back to the bottom of the map when the clock is switched off.
	local indicator = cluster.IndicatorFrame
	if indicator then
		local anchoring = false
		local function PinIndicator()
			if anchoring then
				return
			end
			anchoring = true
			indicator:ClearAllPoints()
			local clock = Module.clock
			if clock and clock:IsShown() then
				indicator:SetPoint("BOTTOM", clock, "TOP", 0, 4)
			else
				indicator:SetPoint("BOTTOM", Minimap, "BOTTOM", 0, 6)
			end
			anchoring = false
		end
		PinIndicator()
		hooksecurefunc(indicator, "SetPoint", PinIndicator)
		if _G.MiniMapIndicatorFrame_UpdatePosition then
			hooksecurefunc("MiniMapIndicatorFrame_UpdatePosition", PinIndicator)
		end
		self.PinIndicator = PinIndicator
	end

	-- Both are flipped and re-pointed when the header side changes.
	if cluster.SetHeaderUnderneath then
		hooksecurefunc(cluster, "SetHeaderUnderneath", function()
			if self.PinDifficulty then
				self.PinDifficulty()
			end
			if self.PinIndicator then
				self.PinIndicator()
			end
		end)
	end
end

-- ---------------------------------------------------------------------------
-- Zoom via mouse wheel
-- ---------------------------------------------------------------------------

-- Shared timer that snaps the zoom back out after a spell of no wheel input, so
-- the map does not sit zoomed in forever. Disabled when the delay is 0.
local zoomResetTimer

-- ---------------------------------------------------------------------------
-- Volume on Ctrl + wheel
-- ---------------------------------------------------------------------------

-- Ctrl with the wheel over the map turns the game's master volume up or down in
-- steps of 5, or 1 with Shift held as well. The new level shows large in the
-- middle of the map and fades away a moment later.
local VOLUME_CVAR = "Sound_MasterVolume"
local volumeText, volumeFade

local function BuildVolumeText()
	local holder = CreateFrame("Frame", nil, Minimap)
	holder:SetAllPoints()
	holder:SetFrameLevel(Minimap:GetFrameLevel() + 20)
	holder:SetAlpha(0)

	volumeText = holder:CreateFontString(nil, "OVERLAY")
	K.SetFont(volumeText, 26, "OUTLINE")
	volumeText:SetPoint("CENTER")

	volumeFade = holder:CreateAnimationGroup()
	volumeFade:SetScript("OnPlay", function()
		holder:SetAlpha(1)
	end)
	volumeFade:SetScript("OnFinished", function()
		holder:SetAlpha(0)
	end)
	local alpha = volumeFade:CreateAnimation("Alpha")
	alpha:SetFromAlpha(1)
	alpha:SetToAlpha(0)
	alpha:SetStartDelay(1)
	alpha:SetDuration(1.5)
	alpha:SetSmoothing("OUT")
end

local function ChangeVolume(delta)
	local current = tonumber(GetCVar(VOLUME_CVAR)) or 0
	local step = IsShiftKeyDown() and 1 or 5
	local percent = math.floor(current * 100 + 0.5) + (delta > 0 and step or -step)
	percent = math.max(0, math.min(100, percent))
	SetCVar(VOLUME_CVAR, percent / 100)

	if not volumeText then
		BuildVolumeText()
	end
	-- Muted reads red, quiet (under 30) reads orange, the rest plain.
	local color = percent == 0 and K.Colors.negative or (percent < 30 and K.Colors.warning or K.Colors.text)
	volumeText:SetTextColor(color[1], color[2], color[3])
	volumeText:SetFormattedText("%s %d%%", _G.VOLUME or "Volume", percent)
	volumeFade:Stop()
	volumeFade:Play()
end

local function OnMouseWheel(_, delta)
	if C.Minimap.VolumeWheel and IsControlKeyDown() then
		ChangeVolume(delta)
		return
	end

	local zoom = Minimap:GetZoom()
	if delta > 0 then
		if zoom < Minimap:GetZoomLevels() - 1 then
			Minimap:SetZoom(zoom + 1)
		end
	elseif zoom > 0 then
		Minimap:SetZoom(zoom - 1)
	end

	local delay = C.Minimap.ZoomResetDelay or 0
	if delay > 0 then
		if zoomResetTimer then
			zoomResetTimer:Cancel()
		end
		zoomResetTimer = C_Timer.NewTimer(delay, function()
			if Minimap:GetZoom() > 0 then
				Minimap:SetZoom(0)
			end
		end)
	end
end

-- The hybrid minimap (archaeology digsites and the like) draws over the minimap
-- with its own circular canvas, so out of the box it ignores our wheel zoom and
-- keeps a round shape that clashes with our square map. Match it to ours, wheel
-- zoom on the canvas and a square mask. Loaded on demand, so this runs once its
-- addon is present.
function Module:SetupHybridMinimap()
	local hybrid = _G.HybridMinimap
	if not hybrid then
		return
	end
	if hybrid.MapCanvas then
		hybrid.MapCanvas:EnableMouseWheel(true)
		hybrid.MapCanvas:SetScript("OnMouseWheel", OnMouseWheel)
	end
	if C.Minimap.Square and hybrid.CircleMask and hybrid.CircleMask.SetTexture then
		hybrid.CircleMask:SetTexture(C.Media.Textures.White8x8)
	end
end

-- ---------------------------------------------------------------------------
-- Settings that apply at once
-- ---------------------------------------------------------------------------

-- The map's mover, set once the map is built, and the hover watch behind Fade
-- Until Hover, nil while that option was off at load.
local mapMover, fadeWatch
local appliedSize

local function FadedAlpha()
	return C.Minimap.FadeAlpha or 0.25
end

local function ApplySize()
	local size = C.Minimap.Size
	if appliedSize == size then
		return
	end
	appliedSize = size
	Minimap:SetSize(size, size)
	mapMover:SetSize(size, size)
	-- A zoom step and back, in case the client keeps the map picture it drew for
	-- the old size.
	local zoom = Minimap:GetZoom()
	Minimap:SetZoom(zoom > 0 and zoom - 1 or 1)
	Minimap:SetZoom(zoom)
end

-- The player buffs, which are secure, hang off the map by default, so none of
-- this may run in combat.
local function ApplyNow()
	if InCombatLockdown() then
		K.DeferCombat("MinimapSettings", ApplyNow)
		return
	end
	ApplySize()
	if fadeWatch then
		Minimap:SetAlpha(fadeWatch.over and 1 or FadedAlpha())
	end
	Module:ApplyLocation()
	Module:ApplyClock()
	Module:ApplyPerformance()
	-- After the performance readout, since the coordinates sit under it.
	Module:ApplyCoords()
	-- The mail icon sits above the clock, or on the map's edge without one.
	if Module.PinIndicator then
		Module.PinIndicator()
	end
	if Module.LayoutButtons then
		Module.LayoutButtons()
	end
	-- A clock first switched on now has to sit above the right-click overlay too.
	if Module.RaiseOverClicker then
		Module:RaiseOverClicker()
	end
end

-- Called by the options after a change. A slider calls this on every step, so
-- a burst is applied once a frame.
function Module:ApplySettings()
	if mapMover then
		K.Coalesce("Minimap.Settings", 0, ApplyNow)
	end
end

-- ---------------------------------------------------------------------------
-- Enable
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	settled = true
	if not C.Minimap.Enable then
		return
	end

	local db = C.Minimap
	local size = db.Size
	mapShape = db.Square and "SQUARE" or "ROUND"

	-- Square mask for a clean bordered look. Blizzard puts its round mask back
	-- every time Rotate Minimap is changed (UpdateMinimapConfig), so it is set
	-- again after that runs.
	if db.Square and Minimap.SetMaskTexture then
		Minimap:SetMaskTexture(C.Media.Textures.White8x8)
		local cluster = _G.MinimapCluster
		if cluster and cluster.UpdateMinimapConfig then
			hooksecurefunc(cluster, "UpdateMinimapConfig", function()
				Minimap:SetMaskTexture(C.Media.Textures.White8x8)
			end)
		end
	end

	Minimap:SetSize(size, size)

	-- The map is still inside Blizzard's minimap container, which Edit Mode's
	-- minimap Size setting scales. Our size and mover decide how big it is, so
	-- the map takes the opposite scale and stays the size the mover shows.
	local container = _G.MinimapCluster and _G.MinimapCluster.MinimapContainer
	local function KeepSize()
		local scale = container and container:GetScale() or 1
		if scale and scale > 0 then
			Minimap:SetScale(1 / scale)
		end
	end
	if container then
		KeepSize()
		if _G.EventRegistry then
			_G.EventRegistry:RegisterCallback("Minimap.OnScaleUpdated", KeepSize, self)
		end
	end

	-- Position through a mover so it lands where the user put it, defaulting to
	-- the top right corner like the original layout.
	local mover = K.CreateMover(Minimap, "Minimap", "Minimap", { "TOPRIGHT", UIParent, "TOPRIGHT", -4, -4 }, size, size)
	Minimap:ClearAllPoints()
	Minimap:SetPoint("TOPRIGHT", mover)
	mapMover, appliedSize = mover, size

	-- Border in the KkthnxUI style, optional.
	if db.ShowBorder ~= false then
		-- Kept off the frame: Minimap is Blizzard's, so no field goes on it.
		K.CreateBorder(Minimap, nil, nil, true)
	end

	-- Mouse wheel zoom, the right-click menu is wired up in Tracking.lua.
	Minimap:EnableMouseWheel(true)
	Minimap:SetScript("OnMouseWheel", OnMouseWheel)
	if self.SetupClickMenu then
		self:SetupClickMenu()
	end

	-- Fade the map out until you hover it, so it sits quietly when you are not
	-- reading it. The shared hover poll (Core/HoverWatch.lua) asks the map and the
	-- button flyout, which sits outside the map and fades with it as a child, and
	-- the alpha is only written when hover flips.
	if db.MouseoverFade then
		fadeWatch = K.WatchHover(function()
			if Minimap:IsMouseOver() then
				return true
			end
			local panel = Module.buttonPanel
			return panel and panel:IsShown() and panel:IsMouseOver() or false
		end, function(over)
			Minimap:SetAlpha(over and 1 or FadedAlpha())
		end)
	end

	-- Strip the leftover Blizzard clutter (calendar, clock, zone text, compass).
	HideBlizzardBits()
	TidyQueueStatus()

	-- Datatexts, built in Location.lua and Time.lua.
	if self.CreateLocation then
		self:CreateLocation()
	end
	if self.CreateClock then
		self:CreateClock()
	end
	if self.CreateCoords then
		self:CreateCoords()
	end
	if self.CreatePerformance then
		self:CreatePerformance()
	end

	-- After the datatexts, since the mail indicator anchors above the clock.
	self:TidyIndicators()

	-- Corral stray addon minimap buttons into a tidy hover panel.
	if db.CollectButtons and self.CollectButtons then
		self:CollectButtons()
	end

	-- Everything clickable on the map now exists, so keep it above the overlay
	-- that takes the right click (Tracking.lua).
	if self.RaiseOverClicker then
		self:RaiseOverClicker()
	end

	-- Match the hybrid (digsite) minimap to ours. It is load-on-demand, so style it
	-- now if present, otherwise wait for its addon.
	K.OnAddOnLoaded("Blizzard_HybridMinimap", function()
		Module:SetupHybridMinimap()
	end)
end
