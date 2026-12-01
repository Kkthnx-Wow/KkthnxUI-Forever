--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/TravelPins.lua
	Purpose:
		Travel pins on the world map: flight masters of your faction, dungeon and
		raid entrances, and boats, zeppelins and the like. Forever draws none of
		these itself, the game's flight point layer is switched off by
		C_TaxiMap.ShouldMapShowTaxiNodes and its entrance layer needs Encounter
		Journal data Forever does not have.

		Flight points and classic entrances come from TravelData.lua, generated
		from the client's own tables. Docks, zeppelin towers and Forever's new
		dungeons have no position in the client, so /kk mappin records one where
		you stand, kept for the account and shown at once, and /kk mappins hands
		the list over to copy, so it can be built into the data.

		Each kind has its own switch in the map's filter menu and in the config.
		Hovering a pin names it, a left click sets a waypoint there.

		Nothing of Blizzard's map is written. The pins are frames of our own on
		a frame of ours over the canvas, moved by hooks on the map's own
		OnMapChanged and OnCanvasScaleChanged, so they keep their size on screen
		at every zoom.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("WorldMap")

local _G = _G
local C_Map = C_Map
local C_Texture = C_Texture
local CreateFrame = CreateFrame
local GameTooltip = GameTooltip
local GetRealZoneText = _G.GetRealZoneText
local concat = table.concat
local format = string.format
local hooksecurefunc = hooksecurefunc
local ipairs = ipairs

-- The four switches. Captured kinds fold into these: a boat, zeppelin, tram or
-- portal is a transport.
-- The atlases are the ones the retail map uses, %s being Alliance, Horde or
-- Neutral. A pin takes its atlas's own size the way the game's map pins do
-- (BaseMapPoiPinMixin uses the atlas size), so the kinds match. size is used
-- only for the plain file a client without the atlas falls back to, and rares
-- keep a fixed size.
local KINDS = {
	flight = { setting = "TravelFlight", atlases = { "TaxiNode_%s", "FlightPath" }, size = 18, file = "Interface\\Minimap\\Tracking\\FlightMaster" },
	dungeon = { setting = "TravelDungeon", atlases = { "Dungeon" }, size = 20, file = "Interface\\Minimap\\Tracking\\Profession" },
	raid = { setting = "TravelRaid", atlases = { "Raid" }, size = 22, file = "Interface\\Minimap\\Tracking\\Profession" },
	transport = { setting = "TravelTransport", atlases = { "TaxiNode_Continent_%s_Timed", "TaxiNode_Continent_Neutral" }, size = 20, file = "Interface\\Minimap\\Tracking\\FlightMaster" },
	-- Rares you have met, from the rare alert's history (QoL/RareAlert.lua).
	rare = { setting = "TravelRares", atlases = { "VignetteKill" }, size = 18, fixed = true, file = "Interface\\Minimap\\Tracking\\Profession" },
}
local FACTION_ATLAS = { A = "Alliance", H = "Horde", N = "Neutral" }
local KIND_ORDER = { "flight", "dungeon", "raid", "transport", "rare" }

local CAPTURE_KINDS = { boat = "transport", zeppelin = "transport", tram = "transport", portal = "transport", dungeon = "dungeon", raid = "raid" }

local function KindLabel(kind)
	if kind == "flight" then
		return L["Flight Masters"]
	elseif kind == "dungeon" then
		return L["Dungeon Entrances"]
	elseif kind == "raid" then
		return L["Raid Entrances"]
	elseif kind == "rare" then
		return L["Rares Seen"]
	end
	return L["Boats and Zeppelins"]
end

-- The first atlas this client has, else the file, and the pin sized to it.
local function ApplyIcon(pin, kind, faction)
	local info = KINDS[kind]
	local side = FACTION_ATLAS[faction] or "Neutral"
	for _, name in ipairs(info.atlases) do
		local atlas = format(name, side)
		local atlasInfo = C_Texture and C_Texture.GetAtlasInfo and C_Texture.GetAtlasInfo(atlas)
		if atlasInfo then
			pin.Icon:SetAtlas(atlas)
			if info.fixed or not (atlasInfo.width and atlasInfo.width > 0) then
				pin:SetSize(info.size, info.size)
			else
				pin:SetSize(atlasInfo.width, atlasInfo.height)
			end
			return
		end
	end
	pin.Icon:SetTexture(info.file)
	pin:SetSize(info.size, info.size)
end

local function Enabled(kind)
	local setting = KINDS[kind] and KINDS[kind].setting
	return setting and C.WorldMap[setting] ~= false
end

local function PlayerFaction()
	local faction = K.Faction
	return faction == "Alliance" and "A" or faction == "Horde" and "H" or "N"
end

-- ---------------------------------------------------------------------------
-- Pins
-- ---------------------------------------------------------------------------

local holder
local pins = {}
local used = 0

local function OnEnter(self)
	local info = self.info
	if not info then
		return
	end
	GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
	GameTooltip:AddLine(info.name, 1, 1, 1)
	GameTooltip:AddLine(info.label, 1, 0.82, 0)
	if info.detail then
		local soft = K.Colors.secondary
		GameTooltip:AddLine(info.detail, soft[1], soft[2], soft[3])
	end
	if info.faction == "A" then
		GameTooltip:AddLine(_G.FACTION_ALLIANCE, 0.4, 0.6, 1)
	elseif info.faction == "H" then
		GameTooltip:AddLine(_G.FACTION_HORDE, 1, 0.3, 0.3)
	end
	local muted = K.Colors.muted
	GameTooltip:AddLine(L["Click to set a waypoint here."], muted[1], muted[2], muted[3])
	GameTooltip:Show()
end

local function OnLeave()
	GameTooltip:Hide()
end

local function OnClick(self)
	local info = self.info
	if info and Module.SetWaypointAt then
		Module.SetWaypointAt(info.mapID, info.x, info.y)
	end
end

local function AcquirePin()
	used = used + 1
	local pin = pins[used]
	if not pin then
		-- A one pixel anchor sits at the map spot unscaled, and the button rides it
		-- at the inverse of the canvas scale, so offsets never mix with the scale.
		local anchor = CreateFrame("Frame", nil, holder)
		anchor:SetSize(1, 1)
		pin = CreateFrame("Button", nil, anchor)
		pin:SetPoint("CENTER")
		pin:RegisterForClicks("LeftButtonUp")
		pin:SetScript("OnEnter", OnEnter)
		pin:SetScript("OnLeave", OnLeave)
		pin:SetScript("OnClick", OnClick)
		pin.Icon = pin:CreateTexture(nil, "ARTWORK")
		pin.Icon:SetAllPoints()
		pin.anchor = anchor
		pin.info = {}
		pins[used] = pin
	end
	return pin
end

local function Rescale()
	if not holder or not holder:IsShown() then
		return
	end
	local scale = _G.WorldMapFrame:GetCanvasScale()
	local inverse = (scale and scale > 0) and 1 / scale or 1
	for i = 1, used do
		pins[i]:SetScale(inverse)
	end
end

local function Place(mapID, x, y, kind, name, faction, detail)
	local pin = AcquirePin()
	local width, height = holder:GetSize()
	pin.anchor:ClearAllPoints()
	pin.anchor:SetPoint("CENTER", holder, "TOPLEFT", x * width, -y * height)
	pin.anchor:Show()
	if pin.kind ~= kind or pin.faction ~= faction then
		pin.kind, pin.faction = kind, faction
		ApplyIcon(pin, kind, faction)
	end
	local info = pin.info
	info.mapID, info.x, info.y = mapID, x, y
	info.name, info.label, info.faction, info.detail = name, KindLabel(kind), faction, detail
	pin:Show()
end

-- Instance names are read in game so they follow the client's language.
local function PinName(entry)
	local kind, id = entry[3], entry[4]
	-- ID 0 is a place with no instance behind it, and GetRealZoneText(0) would
	-- name the continent.
	if (kind == "dungeon" or kind == "raid") and id and id > 0 and GetRealZoneText then
		local name = GetRealZoneText(id)
		if name and name ~= "" then
			return name
		end
	end
	return entry[6]
end

local function IsContinent(mapID)
	local info = C_Map.GetMapInfo(mapID)
	return info and Enum.UIMapType and info.mapType == Enum.UIMapType.Continent
end

local function Refresh()
	if not holder then
		return
	end
	for i = 1, used do
		pins[i]:Hide()
		pins[i].anchor:Hide()
	end
	used = 0
	local map = _G.WorldMapFrame
	local mapID = map and map:GetMapID()
	if not mapID or not C.WorldMap.TravelPins then
		return
	end

	-- Map Reveal draws its tiles on the exploration pin, so sit just above it.
	-- That pin lives near the bottom of the game's pin levels, so the quest and
	-- other game pins stay on top of ours.
	if map.EnumeratePinsByTemplate then
		local top = holder:GetParent():GetFrameLevel()
		for pin in map:EnumeratePinsByTemplate("MapExplorationPinTemplate") do
			top = math.max(top, pin:GetFrameLevel())
		end
		holder:SetFrameLevel(top + 1)
	end

	local faction = PlayerFaction()
	-- Like retail, a continent shows none of these. Flight points, entrances,
	-- boats and zeppelins wait until you open a zone.
	local data = not IsContinent(mapID) and Module.TravelData and Module.TravelData[mapID]
	for _, entry in ipairs(data or {}) do
		local kind = entry[3]
		-- Like retail, flight points, boats and zeppelins of the other faction are hidden.
		local sided = kind == "flight" or kind == "transport"
		if Enabled(kind) and (not sided or entry[5] == "N" or entry[5] == faction) then
			Place(mapID, entry[1], entry[2], kind, PinName(entry), sided and entry[5] or nil)
		end
	end

	-- Rares you have met, where you last saw each one.
	if Enabled("rare") then
		local qol = K:GetModule("QoL", true)
		local seen = qol and qol.RareHistoryFor and qol:RareHistoryFor(mapID)
		if seen then
			local now = time()
			for _, entry in ipairs(seen) do
				local detail = format(L["Last seen %s, %d times"], qol.RareAgo(now - entry.last), entry.n or 1)
				Place(mapID, entry.x, entry.y, "rare", entry.name, nil, detail)
			end
		end
	end

	-- Captured pins are all entrances and transports, so they show only on the
	-- zone they were taken in.
	local captures = _G.KkthnxUIDB and _G.KkthnxUIDB.mapPins
	if captures and #captures > 0 then
		for _, capture in ipairs(captures) do
			local kind = CAPTURE_KINDS[capture.kind]
			if kind and Enabled(kind) and capture.mapID == mapID then
				Place(mapID, capture.x, capture.y, kind, capture.name, nil)
			end
		end
	end
	Rescale()
end
Module.RefreshTravelPins = Refresh

-- ---------------------------------------------------------------------------
-- Capture
-- ---------------------------------------------------------------------------

-- /kk mappin <boat|zeppelin|tram|portal|dungeon|raid> <name>
function Module:CaptureMapPin(text)
	local kind, name = (text or ""):match("^(%S+)%s*(.-)%s*$")
	kind = kind and kind:lower()
	if kind == "undo" then
		local list = _G.KkthnxUIDB.mapPins
		local last = list and list[#list]
		if last then
			list[#list] = nil
			K.Print(format(L["Removed the map pin %s."], last.name))
			Refresh()
		end
		return
	end
	-- Once captures are built into the addon's own data they would show twice, so
	-- this drops every one at once.
	if kind == "clear" then
		local list = _G.KkthnxUIDB.mapPins
		local count = list and #list or 0
		_G.KkthnxUIDB.mapPins = nil
		K.Print(format(L["Removed %d saved map pins."], count))
		Refresh()
		return
	end
	if not (kind and CAPTURE_KINDS[kind]) or name == "" then
		K.Print(L["Usage: /kk mappin boat|zeppelin|tram|portal|dungeon|raid <name>, or /kk mappin undo, or /kk mappin clear"])
		return
	end
	local mapID = C_Map.GetBestMapForUnit("player")
	local pos = mapID and C_Map.GetPlayerMapPosition(mapID, "player")
	local continent, world
	if pos then
		continent, world = C_Map.GetWorldPosFromMapPos(mapID, pos)
	end
	if not (pos and continent and world) then
		K.Print(L["Your position can't be read here."])
		return
	end
	local x, y = pos:GetXY()
	local wx, wy = world:GetXY()
	_G.KkthnxUIDB.mapPins = _G.KkthnxUIDB.mapPins or {}
	local list = _G.KkthnxUIDB.mapPins
	list[#list + 1] = { kind = kind, name = name, mapID = mapID, x = x, y = y, continent = continent, wx = wx, wy = wy }
	K.Print(format(L["Map pin %s saved at %s. /kk mappins lists them to copy."], name, K.FormatCoords(x * 100, y * 100)))
	Refresh()
end

-- /kk mappins. One line per pin, ready to copy.
function Module:ExportMapPins()
	local list = _G.KkthnxUIDB and _G.KkthnxUIDB.mapPins
	if not list or #list == 0 then
		K.Print(L["No map pins saved yet. Stand at a dock or entrance and type /kk mappin boat Menethil Harbor."])
		return
	end
	local lines = {}
	for i, pin in ipairs(list) do
		lines[i] = format("%s;%s;%d;%.4f;%.4f;%d;%.2f;%.2f", pin.kind, pin.name, pin.mapID, pin.x, pin.y, pin.continent, pin.wx, pin.wy)
	end
	K.ShowCopyText(format(L["Map Pins (%d)"], #lines), concat(lines, "\n"))
end

-- ---------------------------------------------------------------------------
-- Setup
-- ---------------------------------------------------------------------------

local function AddFilterMenu()
	if not (_G.Menu and _G.Menu.ModifyMenu) then
		return
	end
	_G.Menu.ModifyMenu("MENU_WORLD_MAP_TRACKING", function(_, root)
		root:CreateDivider()
		root:CreateTitle(L["Travel Pins"])
		for _, kind in ipairs(KIND_ORDER) do
			local setting = KINDS[kind].setting
			root:CreateCheckbox(KindLabel(kind), function()
				return C.WorldMap[setting] ~= false
			end, function()
				K:SetConfig({ "WorldMap", setting }, C.WorldMap[setting] == false)
				Refresh()
			end)
		end
	end)
end

function Module:SetupTravelPins()
	if not C.WorldMap.TravelPins or holder then
		return
	end
	local map = _G.WorldMapFrame
	if not (map and map.GetCanvas and map.GetMapID) then
		return
	end
	local canvas = map:GetCanvas()
	holder = CreateFrame("Frame", nil, canvas)
	holder:SetAllPoints(canvas)
	-- Pin frame levels are absolute and start well above the canvas, so the
	-- real level is set on every refresh, just over the exploration pin.

	hooksecurefunc(map, "OnMapChanged", Refresh)
	hooksecurefunc(map, "OnCanvasScaleChanged", Rescale)
	map:HookScript("OnShow", Refresh)
	AddFilterMenu()
	Refresh()
end
