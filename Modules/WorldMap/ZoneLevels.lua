--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/ZoneLevels.lua
	Purpose:
		On a continent map, show the level range of the hovered zone under its
		name, coloured by how it sits against your level the way the game colours
		it. The game draws this itself from C_Map.GetMapLevels, which returns 0
		on Forever, so the ranges live here. Where the game ever has its own data
		for a zone, its own line wins and ours stays empty.

		Classic zones use their standard level ranges, checked on 2026-12-07
		against three Forever sources: the exploration levels of each zone's
		open-world sub-areas in the 1.60.1.71309 AreaTable, mob spawn levels and
		quest levels. Where two of them moved an end by three levels or more, the
		AreaTable range is used (Duskwood, Alterac Mountains). Zephras Isle is the
		1 to 12 Blizzard gives it, the Riverglades its AreaTable spread, and Mount
		Hyjal and Shen'dralas, which have no AreaTable levels, the levels of their
		quests. Cities and Moonglade show nothing.

		Nothing of the map is written. A hook on the area label's name text sees
		each new name, and the range goes in a text of our own under it. Names
		come from C_Map.GetMapInfo, so it works in every client language.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("WorldMap")

local _G = _G
local C_Map = C_Map
local UnitLevel = UnitLevel
local format = string.format
local pairs = pairs

-- uiMapID = { min, max }
local LEVELS = {
	-- Kalimdor
	[1411] = { 1, 10 }, -- Durotar
	[1412] = { 1, 10 }, -- Mulgore
	[1438] = { 1, 10 }, -- Teldrassil
	[1413] = { 10, 25 }, -- The Barrens
	[1439] = { 10, 20 }, -- Darkshore
	[1442] = { 15, 27 }, -- Stonetalon Mountains
	[1440] = { 18, 30 }, -- Ashenvale
	[1441] = { 25, 35 }, -- Thousand Needles
	[1443] = { 30, 40 }, -- Desolace
	[1445] = { 35, 45 }, -- Dustwallow Marsh
	[1444] = { 40, 50 }, -- Feralas
	[1446] = { 40, 50 }, -- Tanaris
	[1447] = { 45, 55 }, -- Azshara
	[1448] = { 48, 55 }, -- Felwood
	[1449] = { 48, 55 }, -- Un'Goro Crater
	[1451] = { 55, 60 }, -- Silithus
	[1452] = { 55, 60 }, -- Winterspring
	-- Eastern Kingdoms
	[1426] = { 1, 10 }, -- Dun Morogh
	[1429] = { 1, 10 }, -- Elwynn Forest
	[1420] = { 1, 10 }, -- Tirisfal Glades
	[1432] = { 10, 20 }, -- Loch Modan
	[1421] = { 10, 20 }, -- Silverpine Forest
	[1436] = { 10, 20 }, -- Westfall
	[1433] = { 15, 25 }, -- Redridge Mountains
	[1431] = { 19, 30 }, -- Duskwood
	[1424] = { 20, 30 }, -- Hillsbrad Foothills
	[1437] = { 20, 30 }, -- Wetlands
	[1416] = { 27, 39 }, -- Alterac Mountains
	[1417] = { 30, 40 }, -- Arathi Highlands
	[1434] = { 30, 45 }, -- Stranglethorn Vale
	[1418] = { 35, 45 }, -- Badlands
	[1435] = { 35, 45 }, -- Swamp of Sorrows
	[1425] = { 40, 50 }, -- The Hinterlands
	[1427] = { 43, 50 }, -- Searing Gorge
	[1419] = { 45, 55 }, -- Blasted Lands
	[1428] = { 50, 58 }, -- Burning Steppes
	[1422] = { 51, 58 }, -- Western Plaguelands
	[1423] = { 53, 60 }, -- Eastern Plaguelands
	[1430] = { 55, 60 }, -- Deadwind Pass
	-- Forever's own zones.
	[2521] = { 1, 12 }, -- Zephras Isle
	[2548] = { 36, 44 }, -- Riverglades
	[2482] = { 55, 60 }, -- Mount Hyjal
	[2652] = { 38, 45 }, -- Shen'dralas
}

-- Localized zone name to its uiMapID, built on first use.
local byName

local function ZoneByName(name)
	if not byName then
		byName = {}
		for mapID in pairs(LEVELS) do
			local info = C_Map.GetMapInfo(mapID)
			if info and info.name then
				byName[info.name] = mapID
			end
		end
	end
	return byName[name]
end

-- The game's own colouring for a zone range against your level.
local function RangeColor(low, high)
	local level = UnitLevel("player")
	local color
	if level < low then
		color = _G.GetQuestDifficultyColor and _G.GetQuestDifficultyColor(low)
	elseif level > high then
		-- Two under the top, as the game does, so a zone fully below you is not yellow.
		color = _G.GetQuestDifficultyColor and _G.GetQuestDifficultyColor(high - 2)
	else
		color = _G.QuestDifficultyColors and _G.QuestDifficultyColors.difficult
	end
	return color or K.Colors.secondary
end

local function IsContinentShown()
	local map = _G.WorldMapFrame
	return map and map.GetMapID and Module.IsContinent(map:GetMapID()) or false
end

-- The area label and our line under it, built once and reused across toggles.
local label, line

local function BuildLine()
	if line then
		return true
	end
	local map = _G.WorldMapFrame
	if not (map and map.dataProviders) then
		return false
	end
	for provider in pairs(map.dataProviders) do
		if provider.Label and provider.Label.Name and provider.Label.Description then
			label = provider.Label
			break
		end
	end
	if not label then
		return false
	end
	line = label:CreateFontString(nil, "OVERLAY")
	line:SetFontObject(label.Description:GetFontObject() or _G.GameFontNormal)
	line:SetPoint("TOP", label.Description, "BOTTOM", 0, -2)
	line:Hide()
	return true
end

-- Blizzard's label clears and sets its name again on every frame, so the last
-- answer stands until the name, the map or your level changes.
local lastName, lastMap, lastLevel

local function OnNameSet(_, name)
	local shownMap, level = _G.WorldMapFrame:GetMapID(), UnitLevel("player")
	if name == lastName and shownMap == lastMap and level == lastLevel then
		return
	end
	lastName, lastMap, lastLevel = name, shownMap, level

	local mapID = name and name ~= "" and IsContinentShown() and ZoneByName(name)
	local range = mapID and LEVELS[mapID]
	if not range then
		line:Hide()
		return
	end
	-- The game already shows its own range when it has one.
	local low, high = C_Map.GetMapLevels(mapID)
	if low and high and low > 0 and high > 0 then
		line:Hide()
		return
	end
	local color = RangeColor(range[1], range[2])
	line:SetTextColor(color.r or color[1], color.g or color[2], color.b or color[3])
	line:SetText(format("%s %d-%d", _G.LEVEL or "Level", range[1], range[2]))
	line:Show()
end

-- Runs as a live feature: StopFeature switches the hook off.
function Module:SetupZoneLevels()
	if not BuildLine() then
		return
	end
	lastName, lastMap, lastLevel = nil, nil, nil
	self:SecureHook(label.Name, "SetText", OnNameSet)
	-- Switched on while a zone is already hovered: label it now.
	if label:IsShown() then
		OnNameSet(label.Name, label.Name:GetText())
	end
end

-- Match the feature to C.WorldMap.ZoneLevels, at load and from the options
-- window. Does nothing while the map tweaks are off.
function Module:ApplyZoneLevels()
	if not self.mapTweaks then
		return
	end
	if C.WorldMap.ZoneLevels then
		self:StartFeature("ZoneLevels", self.SetupZoneLevels)
		-- No label to hook yet: leave it stopped so a later apply tries again.
		if not line then
			self:StopFeature("ZoneLevels")
		end
	else
		self:StopFeature("ZoneLevels")
		if line then
			line:Hide()
		end
	end
end
