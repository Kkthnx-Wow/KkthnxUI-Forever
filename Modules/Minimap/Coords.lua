--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Minimap/Coords.lua
	Purpose:
		The player coordinates below the minimap. Hidden wherever the map has no
		player position (most instances).
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Minimap")

local _G = _G

local Minimap = _G.Minimap

-- In percent, or nil where the map has no position or it is secret.
local function PlayerXY()
	local _, x, y = K.PlayerMapXY()
	if not x then
		return nil
	end
	return x * 100, y * 100
end

-- Since 12.1.5 the minimap has its own player coordinates readout, off until the
-- player turns it on in the game settings. Ours takes its place. It is only hidden,
-- not reparented or changed, so turning ours off brings it back.
local function ShowStockCoords(shown)
	local container = _G.MinimapCluster and _G.MinimapCluster.MinimapContainer
	local stock = container and container.PlayerCoords
	if stock then
		stock:SetShown(shown)
	end
end

-- Below the performance readout when it is on, else right below the map. Both
-- strips are 2 above and below their text as it really draws, so the performance
-- one is measured here with this string before it takes its own text.
local function SizeCoords(coords)
	local top = -6
	if C.Minimap.ShowPerformance then
		K.SetFont(coords, C.Minimap.PerformanceFontSize or 13, K.FontOutlineStyle())
		top = -(6 + K.DrawnFontSize(coords) + 4 + 2)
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

	-- The zone name's strip, across the full map width.
	local shade = K.CreateTextShade(Minimap, "ARTWORK", 6)
	shade.Holder:SetPoint("LEFT", Minimap, "LEFT", 0, 0)
	shade.Holder:SetPoint("RIGHT", Minimap, "RIGHT", 0, 0)
	shade.Holder:SetPoint("TOP", coords, "TOP", 0, 2)
	shade.Holder:SetHeight(K.DrawnFontSize(coords) + 4)
	shade:SetColor(K.StripColor[1], K.StripColor[2], K.StripColor[3], K.GradientAlpha.strip)
	shade:Show()
	coords.Shade = shade

	-- A FontString cannot run a ticker, and there is no coordinate event to listen
	-- to. The driver is a child of the minimap, so it stops with it.
	local driver = CreateFrame("Frame", nil, Minimap)
	local function Refresh()
		local x, y = PlayerXY()
		if x then
			coords:SetText(K.FormatCoords(x, y))
		else
			coords:SetText("")
		end
		coords.Shade:SetShown(x ~= nil)
	end
	Refresh()
	coords.Driver, coords.Refresh = driver, Refresh
	K.NewTicker(driver, 0.5, Refresh)
end

-- Applies the options. Built the first time it is switched on. The ticker rests
-- while its driver is hidden.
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
