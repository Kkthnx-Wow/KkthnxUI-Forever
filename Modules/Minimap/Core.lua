--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Core.lua
	Purpose:
		A square, bordered minimap: mover, border, square mask, cleanup of
		Blizzard's extras, mouse wheel zoom and volume. The sibling files add the
		datatexts, the right-click menu and the button collector.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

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
-- shape is set at login and stays until a reload, like the mask. With our map off,
-- another addon's answer is passed on.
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

-- A hidden parent keeps a frame gone even when Blizzard shows it again.
local function Banish(frame)
	if not frame then
		return
	end
	frame:SetParent(K.HiddenParent)
	if frame.UnregisterAllEvents then
		frame:UnregisterAllEvents()
	end
end

local function HideBlizzardBits()
	-- Hidden but keeps its events, because the calendar button writes the reminder
	-- of a calendar event to the chat.
	if _G.GameTimeFrame then
		_G.GameTimeFrame:SetParent(K.HiddenParent)
	end
	Banish(_G.TimeManagerClockButton)
	Banish(_G.MinimapCompassTexture)
	-- The rotated-map ring, shown by Blizzard's UpdateMinimapConfig.
	Banish(_G.MinimapCompassTextureUnderlay)
	-- Hidden but keeps its events. The addon compartment builds its list of addons
	-- on PLAYER_ENTERING_WORLD, and our right-click menu offers that list.
	if _G.AddonCompartmentFrame then
		_G.AddonCompartmentFrame:SetParent(K.HiddenParent)
	end
	-- The zoom buttons hang off the map itself on this client.
	Banish(Minimap.ZoomIn)
	Banish(Minimap.ZoomOut)

	local cluster = _G.MinimapCluster
	if cluster then
		Banish(cluster.ZoneTextButton)
		-- WoW Forever's day and night badge (a sun or moon in a round frame) sits
		-- on top of our border.
		Banish(cluster.DielFrame)
		cluster:EnableMouse(false)
		-- Off the map but kept for its menu logic. Our right-click menu drives
		-- tracking.
		if cluster.Tracking then
			cluster.Tracking:SetScale(0.0001)
			cluster.Tracking:SetAlpha(0)
			cluster.Tracking:EnableMouse(false)
		end
	end
	-- The archaeology and quest "blob" rings Blizzard paints over the map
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

-- The client re-anchors the LFG/queue eye as queues come and go, so hold it in the
-- bottom right corner. Its status popup is pointed off the button.
local function TidyQueueStatus()
	local button = _G.QueueStatusButton
	if not button then
		return
	end
	button:SetParent(Minimap)
	-- The re-entry guard is a local, so nothing is written onto Blizzard's frame.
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

	-- QueueStatusFrameMixin:UpdatePosition re-anchors the popup. The micro menu
	-- container calls it on every layout pass, and it runs again on each hover of
	-- the button, so re-apply after both.
	local popup = _G.QueueStatusFrame
	if popup then
		local pinning
		local function PinPopup()
			if pinning then
				return
			end
			pinning = true
			popup:ClearAllPoints()
			popup:SetPoint("BOTTOMRIGHT", button, "TOPRIGHT", 0, 6)
			pinning = false
		end
		PinPopup()
		if popup.UpdatePosition then
			hooksecurefunc(popup, "UpdatePosition", PinPopup)
		end
		button:HookScript("OnEnter", PinPopup)
	end
end

-- The instance difficulty flag and the mail indicator hang off MinimapCluster and
-- sit against the stock border. Blizzard re-anchors both from two places, so both
-- get a hook: MinimapCluster:SetHeaderUnderneath, when the header moves, and the
-- global MiniMapIndicatorFrame_UpdatePosition, when the tracking button shows or
-- hides.
function Module:TidyIndicators()
	local cluster = _G.MinimapCluster
	if not cluster then
		return
	end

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

	-- Mail, and the crafting order indicator beside it, sit above the clock, or at
	-- the bottom of the map without one.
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
				indicator:SetPoint("BOTTOM", clock, "TOP", 0, 6)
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

-- Zoom and volume

-- Snaps the zoom back out after a spell of no wheel input. Off when the delay is 0.
local zoomResetTimer

-- Ctrl with the wheel over the map changes the master volume in steps of 5, or 1
-- with Shift held as well. The new level shows in the middle of the map and fades
-- away.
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
	-- Muted reads red, under 30 orange.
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
-- with its own round canvas and ignores our wheel zoom. It gets both the zoom and
-- the square mask. Loaded on demand, so this runs once its addon is present.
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

-- Live settings

-- The map's mover, set once the map is built, and the hover watch behind Fade Until
-- Hover, nil while that option was off at load.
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
	-- A zoom step and back, in case the client keeps the picture it drew for the
	-- old size.
	local zoom = Minimap:GetZoom()
	Minimap:SetZoom(zoom > 0 and zoom - 1 or 1)
	Minimap:SetZoom(zoom)
end

-- The player buffs are secure and hang off the map by default, so none of this may
-- run in combat.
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
	-- After the performance readout, because the coordinates sit under it.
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

-- Called by the options after a change. A slider calls this on every step, so a
-- burst is applied once a frame.
function Module:ApplySettings()
	if mapMover then
		K.Coalesce("Minimap.Settings", 0, ApplyNow)
	end
end

function Module:OnEnable()
	settled = true
	if not C.Minimap.Enable then
		return
	end

	local db = C.Minimap
	local size = db.Size
	mapShape = db.Square and "SQUARE" or "ROUND"

	-- Blizzard puts its round mask back every time Rotate Minimap is changed
	-- (UpdateMinimapConfig), so it is set again after that runs.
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

	-- Edit Mode's minimap Size setting scales Blizzard's container, which the map
	-- is still inside. The map takes the opposite scale, so it stays the size the
	-- mover shows.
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

	local mover = K.CreateMover(Minimap, "Minimap", L["Minimap"], { "TOPRIGHT", UIParent, "TOPRIGHT", -6, -6 }, size, size)
	Minimap:ClearAllPoints()
	Minimap:SetPoint("TOPRIGHT", mover)
	mapMover, appliedSize = mover, size

	if db.ShowBorder ~= false then
		-- Kept off the frame: Minimap is Blizzard's, so no field goes on it.
		K.CreateBorder(Minimap, nil, nil, true)
	end

	-- The right-click menu is wired up in Tracking.lua.
	Minimap:EnableMouseWheel(true)
	Minimap:SetScript("OnMouseWheel", OnMouseWheel)
	if self.SetupClickMenu then
		self:SetupClickMenu()
	end

	-- The shared hover poll (Core/HoverWatch.lua) asks the map and the button
	-- flyout, which sits outside the map and fades with it as a child. The alpha is
	-- only written when hover flips.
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

	HideBlizzardBits()
	TidyQueueStatus()

	-- Built in Location.lua and Time.lua.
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

	-- After the datatexts, because the mail indicator anchors above the clock.
	self:TidyIndicators()

	if db.CollectButtons and self.CollectButtons then
		self:CollectButtons()
	end

	-- Everything clickable on the map now exists, so lift it above the overlay that
	-- takes the right click (Tracking.lua).
	if self.RaiseOverClicker then
		self:RaiseOverClicker()
	end

	K.OnAddOnLoaded("Blizzard_HybridMinimap", function()
		Module:SetupHybridMinimap()
	end)
end
