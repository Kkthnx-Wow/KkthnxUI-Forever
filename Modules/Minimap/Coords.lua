--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Coords.lua
	Purpose:
		A small player-coordinate readout centered just below the minimap, updated
		on a light throttle. Hidden wherever the map has no player position (most
		instances), so it never shows a stale or zeroed reading.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Minimap")

local _G = _G
local C_Map = _G.C_Map
local IsSecret = K.IsSecret

local Minimap = _G.Minimap

local function PlayerXY()
	if not (C_Map and C_Map.GetBestMapForUnit and C_Map.GetPlayerMapPosition) then
		return nil
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	if not mapID then
		return nil
	end
	local pos = C_Map.GetPlayerMapPosition(mapID, "player")
	if not pos then
		return nil
	end
	local x, y = pos:GetXY()
	-- Guard the Midnight secret case before any arithmetic or formatting.
	if not x or not y or IsSecret(x) or IsSecret(y) or (x == 0 and y == 0) then
		return nil
	end
	return x * 100, y * 100
end

-- Since 12.1.5 the minimap carries its own player coordinates readout, off until
-- the player turns it on in the game settings. Ours replaces it, so it is taken
-- off the map rather than printing the same numbers twice. It is only hidden, not
-- reparented or changed, so turning ours off and reloading brings it back.
local function HideStockCoords()
	local container = _G.MinimapCluster and _G.MinimapCluster.MinimapContainer
	local stock = container and container.PlayerCoords
	if stock then
		stock:Hide()
	end
end

function Module:CreateCoords()
	if not C.Minimap.ShowCoords then
		return
	end

	HideStockCoords()

	local coords = Minimap:CreateFontString(nil, "OVERLAY")
	K.SetFont(coords, C.Minimap.LocationFontSize or 12, K.FontOutlineStyle())
	-- Under the performance readout when it is on, which sits right below the map,
	-- its strip ending where this one starts. Without it, right below the map.
	-- Both strips are 2 above and below their text as it really draws, so the
	-- performance one is measured here with this string before it takes its own.
	local top = -6
	if C.Minimap.ShowPerformance then
		K.SetFont(coords, C.Minimap.PerformanceFontSize or 13, K.FontOutlineStyle())
		top = -(4 + K.DrawnFontSize(coords) + 4 + 2)
		K.SetFont(coords, C.Minimap.LocationFontSize or 12, K.FontOutlineStyle())
	end
	coords:SetPoint("TOP", Minimap, "BOTTOM", 0, top)
	coords:SetTextColor(K.Colors.gold[1], K.Colors.gold[2], K.Colors.gold[3])
	coords:SetDrawLayer("OVERLAY", 7)
	self.coords = coords

	-- The same strip the zone name wears, spanning the full map width rather than
	-- hugging the text, so the readouts above and below the map line up.
	local shade = K.CreateTextShade(Minimap, "ARTWORK", 6)
	shade.Holder:SetPoint("LEFT", Minimap, "LEFT", 0, 0)
	shade.Holder:SetPoint("RIGHT", Minimap, "RIGHT", 0, 0)
	shade.Holder:SetPoint("TOP", coords, "TOP", 0, 2)
	shade.Holder:SetHeight(K.DrawnFontSize(coords) + 4)
	shade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	shade:Show()
	coords.Shade = shade

	-- A FontString cannot run a ticker, so a small driver frame on the minimap
	-- polls twice a second and writes the text. There is no coordinate event to
	-- listen to instead. The driver is a child of the minimap, so it stops with it.
	local driver = CreateFrame("Frame", nil, Minimap)
	local function Refresh()
		local x, y = PlayerXY()
		if x then
			coords:SetText(K.FormatCoords(x, y))
			coords:Show()
		else
			coords:SetText("")
		end
		-- No position in instances, so the strip goes with the text.
		coords.Shade:SetShown(x ~= nil)
	end
	Refresh()
	K.NewTicker(driver, 0.5, Refresh)
	self.coordsDriver = driver
end
