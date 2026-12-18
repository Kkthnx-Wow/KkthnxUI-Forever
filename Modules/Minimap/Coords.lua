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

local Minimap = _G.Minimap

-- The player's position in percent, or nil where the map has none or it is secret.
local function PlayerXY()
	local _, x, y = K.PlayerMapXY()
	if not x then
		return nil
	end
	return x * 100, y * 100
end

-- Since 12.1.5 the minimap carries its own player coordinates readout, off until
-- the player turns it on in the game settings. Ours replaces it, so it is taken
-- off the map rather than printing the same numbers twice. It is only hidden, not
-- reparented or changed, so turning ours off brings it back.
local function ShowStockCoords(shown)
	local container = _G.MinimapCluster and _G.MinimapCluster.MinimapContainer
	local stock = container and container.PlayerCoords
	if stock then
		stock:SetShown(shown)
	end
end

-- Under the performance readout when it is on, which sits right below the map,
-- its strip ending where this one starts. Without it, right below the map.
-- Both strips are 2 above and below their text as it really draws, so the
-- performance one is measured here with this string before it takes its own.
local function SizeCoords(coords)
	local top = -6
	if C.Minimap.ShowPerformance then
		K.SetFont(coords, C.Minimap.PerformanceFontSize or 13, K.FontOutlineStyle())
		top = -(4 + K.DrawnFontSize(coords) + 4 + 2)
	end
	K.SetFont(coords, C.Minimap.LocationFontSize or 12, K.FontOutlineStyle())
	coords:ClearAllPoints()
	coords:SetPoint("TOP", Minimap, "BOTTOM", 0, top)
end

function Module:CreateCoords()
	if not C.Minimap.ShowCoords then
		return
	end

	ShowStockCoords(false)

	local coords = Minimap:CreateFontString(nil, "OVERLAY")
	SizeCoords(coords)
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
		else
			coords:SetText("")
		end
		-- No position in instances, so the strip goes with the text.
		coords.Shade:SetShown(x ~= nil)
	end
	Refresh()
	coords.Driver, coords.Refresh = driver, Refresh
	K.NewTicker(driver, 0.5, Refresh)
end

-- Text size, place and on or off from the options. Built the first time it is
-- switched on. The ticker rests while its driver is hidden.
function Module:ApplyCoords()
	local coords = self.coords
	if not coords then
		self:CreateCoords()
		return
	end
	local shown = C.Minimap.ShowCoords and true or false
	SizeCoords(coords)
	coords.Shade.Holder:SetHeight(K.DrawnFontSize(coords) + 4)
	coords:SetShown(shown)
	coords.Driver:SetShown(shown)
	ShowStockCoords(not shown)
	if shown then
		coords.Refresh()
	else
		coords.Shade:Hide()
	end
end
