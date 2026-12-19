--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/Core.lua
	Purpose:
		Two world map quality-of-life features:
			Smaller map   shrink the maximized world map so it no longer swallows
			              the whole screen, keeping it out of the way while questing.
			Coordinates   player and cursor coordinates in a corner of the map, read
			              from C_Map and the scroll container's normalized cursor.

		The coordinates are a font string on the map and touch nothing of
		Blizzard's. The smaller map resizes WorldMapFrame from hooks on
		Maximize, Minimize and UpdateMaximizedSize. That taints the map's pin
		layout and can stop pins from taking clicks, so it is off by default and
		the option calls it experimental.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:NewModule("WorldMap")

local _G = _G
local next = next
local hooksecurefunc = hooksecurefunc
local CreateFrame = CreateFrame

-- Strip the icon markup off the stock "Mouse" label, and the player label.
local MOUSE_LABEL = (_G.MOUSE_LABEL or "Mouse"):gsub("|[TA].-|[ta]", "")
local PLAYER_LABEL = _G.PLAYER or "Player"

-- Where the mouse line sits relative to the player line, the opposite vertical
-- edge, so the two stack cleanly from whichever corner they anchor to.
local INVERTED = {
	TOPLEFT = "BOTTOMLEFT",
	TOPRIGHT = "BOTTOMRIGHT",
	BOTTOMLEFT = "TOPLEFT",
	BOTTOMRIGHT = "TOPRIGHT",
	TOP = "BOTTOM",
	BOTTOM = "TOP",
}

local scale = 0.9
local coords

-- ---------------------------------------------------------------------------
-- Smaller map
-- ---------------------------------------------------------------------------

-- Only frame setters here. Calling Blizzard's own methods (OnFrameSizeChanged,
-- the nav bar refresh) from these hooks runs them, and the pin layout they drive,
-- under our taint, and a later pin acquire then hits a protected call
-- (Button:SetPassThroughButtons) and is blocked. Blizzard fits the
-- canvas to the new size at the next map change.
--
-- The canvas inside the scroll container is left alone. Blizzard keeps its scale
-- in ScrollContainer.currentScale and reads that back for cursor positions,
-- clicks and scroll extents, so a scale set from here put the cursor and clicks
-- in the wrong spot until the next zoom set it back. The map is made smaller
-- through its size alone, in UpdateMaximizedSize, and Blizzard fits the canvas
-- to that.
function Module:SetLargeWorldMap()
	_G.WorldMapFrame:SetScale(1)
end

function Module:SetSmallWorldMap()
	local map = _G.WorldMapFrame
	if not map:IsMaximized() then
		map:ClearAllPoints()
		map:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 16, -94)
	end
end

-- The size last set here, so a second call on a frame that is already shrunk
-- does not shrink it again.
local shrunkWidth, shrunkHeight

function Module:UpdateMaximizedSize()
	local map = _G.WorldMapFrame
	local width, height = map:GetSize()
	-- The size comes back a little rounded, so it is never exactly what was set.
	if shrunkWidth and math.abs(width - shrunkWidth) < 0.5 and math.abs(height - shrunkHeight) < 0.5 then
		return
	end
	local magic = (1 - scale) * 100
	shrunkWidth, shrunkHeight = (width * scale) - (magic + 2), (height * scale) - 2
	map:SetSize(shrunkWidth, shrunkHeight)
end

function Module:SynchronizeDisplayState()
	local map = _G.WorldMapFrame
	if map:IsMaximized() then
		map:ClearAllPoints()
		map:SetPoint("CENTER", UIParent)
	end
end

-- Apply the right state once the map first shows, then stop caring.
function Module:FirstShow()
	local map = _G.WorldMapFrame
	local maxed = map.IsMaximized and map:IsMaximized()
	if maxed then
		self:UpdateMaximizedSize()
		self:SetLargeWorldMap()
	else
		self:SetSmallWorldMap()
	end
end

-- Whether a map is a whole continent rather than a zone. Travel pins and zone
-- levels both draw differently there.
function Module.IsContinent(mapID)
	local info = mapID and _G.C_Map.GetMapInfo(mapID)
	return info and _G.Enum.UIMapType and info.mapType == _G.Enum.UIMapType.Continent or false
end

-- ---------------------------------------------------------------------------
-- Coordinates
-- ---------------------------------------------------------------------------

function Module:UpdateCoords()
	local map = _G.WorldMapFrame
	if not coords or not map:IsShown() then
		return
	end

	-- The cursor position is clamped to 0..1, so off the map art it would read
	-- as the nearest edge. Only the canvas under the mouse gives a real spot.
	local sc = map.ScrollContainer
	local canvas = sc and sc.Child
	if sc and sc:IsMouseOver() and canvas and canvas:IsMouseOver() then
		local mx, my = sc:GetNormalizedCursorPosition()
		if mx and my then
			coords.mouse:SetFormattedText("%s:  %s", MOUSE_LABEL, K.FormatCoords(mx * 100, my * 100))
		else
			coords.mouse:SetText("")
		end
	else
		coords.mouse:SetText("")
	end

	local _, px, py = K.PlayerMapXY()
	if px then
		coords.player:SetFormattedText("%s:  %s", PLAYER_LABEL, K.FormatCoords(px * 100, py * 100))
	else
		coords.player:SetFormattedText("%s:  %s", PLAYER_LABEL, "N/A")
	end
end

function Module:CreateCoords()
	local map = _G.WorldMapFrame

	coords = CreateFrame("Frame", nil, map)
	coords:SetFrameStrata("MEDIUM")
	coords:SetFrameLevel(10)

	local player = coords:CreateFontString(nil, "OVERLAY")
	K.SetFont(player, 13, K.FontOutlineStyle())
	player:SetTextColor(K.Colors.highlight[1], K.Colors.highlight[2], K.Colors.highlight[3])
	coords.player = player

	local mouse = coords:CreateFontString(nil, "OVERLAY")
	K.SetFont(mouse, 13, K.FontOutlineStyle())
	mouse:SetTextColor(1, 1, 0)
	coords.mouse = mouse

	local pos = C.WorldMap.CoordPosition or "BOTTOMLEFT"
	local x = pos:find("RIGHT") and -6 or 6
	local y = pos:find("TOP") and -6 or 6
	player:ClearAllPoints()
	player:SetPoint(pos, map.ScrollContainer, pos, x, y)
	mouse:ClearAllPoints()
	mouse:SetPoint(pos, player, INVERTED[pos] or "TOP", 0, y)

	-- Throttled while the map is up. The holder is parented to the map, so the
	-- OnUpdate stops on its own the moment the map hides.
	coords.elapsed = 0
	coords:SetScript("OnUpdate", function(self, elapsed)
		self.elapsed = self.elapsed + elapsed
		if self.elapsed > 0.1 then
			self.elapsed = 0
			Module:UpdateCoords()
		end
	end)
end

-- ---------------------------------------------------------------------------
-- Lifecycle
-- ---------------------------------------------------------------------------

function Module:OnEnable()
	-- Waypoints (Waypoint.lua) are a command as much as a map tweak, so they
	-- have their own switch and run even with the map tweaks off.
	if self.SetupWaypoints then
		self:SetupWaypoints()
	end

	-- Arrival time (Navigation.lua) is for any tracked target, tracked quests
	-- included, so it does not wait on the map tweaks either.
	if self.SetupNavigation then
		self:SetupNavigation()
	end

	-- Map fade and the zone map (Extras.lua). Called either way, so turning the
	-- tweaks off still gives the game's own map fade back.
	if self.SetupMapExtras then
		self:SetupMapExtras(C.WorldMap.Enable)
	end

	if not C.WorldMap.Enable then
		return
	end
	local map = _G.WorldMapFrame
	if not map then
		return
	end
	-- The parts below that switch live (reveal, zone levels, travel pins) only
	-- do so once this is set.
	self.mapTweaks = true
	scale = C.WorldMap.Scale or 0.9

	if C.WorldMap.SmallerMap then
		if map.BlackoutFrame then
			if map.BlackoutFrame.Blackout then
				map.BlackoutFrame.Blackout:SetTexture(nil)
			end
			map.BlackoutFrame:EnableMouse(false)
		end
		hooksecurefunc(map, "Maximize", function()
			Module:SetLargeWorldMap()
		end)
		hooksecurefunc(map, "Minimize", function()
			Module:SetSmallWorldMap()
		end)
		hooksecurefunc(map, "SynchronizeDisplayState", function()
			Module:SynchronizeDisplayState()
		end)
		hooksecurefunc(map, "UpdateMaximizedSize", function()
			Module:UpdateMaximizedSize()
		end)

		-- Apply the right state on the first open only.
		local applied
		map:HookScript("OnShow", function()
			if not applied then
				applied = true
				Module:FirstShow()
			end
		end)
	end

	if C.WorldMap.Coordinates then
		-- Drop Blizzard's own coords panel so we do not double up.
		if map.overlayFrames then
			for _, frame in next, map.overlayFrames do
				if frame.PlayerCoords and frame.CursorCoords then
					frame:Hide()
					break
				end
			end
		end
		Module:CreateCoords()
	end

	-- Map reveal (Reveal.lua), the unexplored-overlay drawing and its on-map toggle.
	if self.SetupReveal then
		self:SetupReveal()
	end

	-- Level range under the hovered zone on a continent map (ZoneLevels.lua).
	if self.ApplyZoneLevels then
		self:ApplyZoneLevels()
	end

	-- Flight masters, entrances and transports on the map (TravelPins.lua).
	if self.ApplyTravelPins then
		self:ApplyTravelPins()
	end
end
