-- World map options that switch without a reload: travel pins, zone levels and
-- map reveal start, stop and start again without stacking hooks or frames.

local K, C = sandbox:loadCore()
sandbox:setupConfig()
local env = sandbox.env

-- A map with just what the three parts read. mapID is what GetMapID returns.
local mapID = 1429
local map = sandbox.newFrame(sandbox, "Frame", "WorldMapFrame")
local canvas = sandbox.newFrame(sandbox, "Frame", nil, map)
map.GetCanvas = function()
	return canvas
end
map.GetMapID = function()
	return mapID
end
map.GetCanvasScale = function()
	return 1
end
map.OnMapChanged = function() end
map.OnCanvasScaleChanged = function() end
map.EnumeratePinsByTemplate = function()
	return function() end
end
local label = sandbox.newFrame(sandbox, "Frame")
label.Name = sandbox.newFrame(sandbox, "FontString")
label.Description = sandbox.newFrame(sandbox, "FontString")
-- The sandbox's hooksecurefunc only wraps a method the table holds itself.
label.Name.SetText = function(self, text)
	self.__text = text
end
map.BorderFrame = false
map.dataProviders = { [{ Label = label }] = true }

env.Enum = { UIMapType = { Continent = 2, Zone = 3 } }
local MAPS = {
	[1415] = { name = "Eastern Kingdoms", mapType = 2 },
	[1429] = { name = "Elwynn Forest", mapType = 3 },
}
env.C_Map = {
	GetMapInfo = function(id)
		return MAPS[id]
	end,
	GetMapLevels = function()
		return 0, 0
	end,
	GetBestMapForUnit = function()
		return 1429
	end,
	GetPlayerMapPosition = function()
		return { GetXY = function()
			return 0.5, 0.5
		end }
	end,
}
env.UnitLevel = function()
	return 5
end
env.LEVEL = "Level"
env.QuestDifficultyColors = { difficult = { r = 1, g = 1, b = 0 } }
env.KkthnxUIDB = env.KkthnxUIDB or {}

sandbox:load("Modules/WorldMap/Core.lua")
sandbox:load("Modules/WorldMap/TravelData.lua")
sandbox:load("Modules/WorldMap/ServiceData.lua")
sandbox:load("Modules/WorldMap/TravelPins.lua")
sandbox:load("Modules/WorldMap/ZoneLevels.lua")
sandbox:load("Modules/WorldMap/Reveal.lua")

local M = sandbox:module("WorldMap")
-- What OnEnable sets once the map tweaks are on.
M.mapTweaks = true

local function framesUnder(parent, kind)
	local list = {}
	for _, f in ipairs(sandbox.frames) do
		if f.__parent == parent and (not kind or f.__type == kind) then
			list[#list + 1] = f
		end
	end
	return list
end

-- ---------------------------------------------------------------------------
-- Travel pins
-- ---------------------------------------------------------------------------

M:ApplyTravelPins()
local holders = framesUnder(canvas)
check(#holders == 1, "one pin holder on the canvas")
local holder = holders[1]
local function shownPins()
	local n = 0
	for _, anchor in ipairs(framesUnder(holder)) do
		if anchor:IsShown() then
			n = n + 1
		end
	end
	return n
end
check(M:IsFeatureRunning("TravelPins"), "travel pins start")
check(M:IsHooked(map, "OnMapChanged") and M:IsHooked(map, "OnCanvasScaleChanged"), "map hooks are on")
check(holder and holder:IsShown() and shownPins() > 0, "Elwynn pins are drawn")
local mapChanged = map.OnMapChanged

-- The campfire shows for its own faction, and its switch hides it.
local function Campfire()
	for _, anchor in ipairs(framesUnder(holder)) do
		for _, pin in ipairs(framesUnder(anchor)) do
			if pin.kind == "camp" and pin:IsShown() then
				return pin
			end
		end
	end
end
local faction = K.Faction
K.Faction = "Horde"
M.RefreshTravelPins()
check(not Campfire(), "the Horde does not see Elwynn's campfire")
K.Faction = "Alliance"
M.RefreshTravelPins()
local fire = Campfire()
check(fire and fire.info.name == "Sam Sarsaparilla", "the Alliance sees Elwynn's campfire")
check(fire and fire.info.x == 0.449 and fire.info.y == 0.632, "on the spot of the fire")
check(fire and type(fire.info.detail) == "string", "with what to do there")
C.WorldMap.TravelCamp = false
M.RefreshTravelPins()
check(not Campfire(), "its switch hides it")
C.WorldMap.TravelCamp = true
K.Faction = faction
M.RefreshTravelPins()

C.WorldMap.TravelPins = false
M:ApplyTravelPins()
check(not M:IsFeatureRunning("TravelPins"), "travel pins stop")
check(not M:IsHooked(map, "OnMapChanged") and not M:IsHooked(map, "OnCanvasScaleChanged"), "map hooks are off")
check(not holder:IsShown() and shownPins() == 0, "stop hides the holder and every pin")
map:OnMapChanged()
check(shownPins() == 0, "a map change while off draws nothing")
sandbox:fire("CONFIRM_XP_LOSS")
check(env.KkthnxUIDB.spiritHealers == nil, "no spirit healer is learned while off")

local anchorsBefore = #framesUnder(holder)
C.WorldMap.TravelPins = true
M:ApplyTravelPins()
check(#framesUnder(canvas) == 1, "a restart reuses the holder")
check(holder:IsShown() and shownPins() > 0, "a restart draws the pins again")
check(#framesUnder(holder) == anchorsBefore, "a restart reuses the pin frames")
check(map.OnMapChanged == mapChanged, "a restart does not stack a second hook")
sandbox:fire("CONFIRM_XP_LOSS")
check(env.KkthnxUIDB.spiritHealers ~= nil, "the spirit healer event is back on")

-- ---------------------------------------------------------------------------
-- Zone levels
-- ---------------------------------------------------------------------------

mapID = 1415
M:ApplyZoneLevels()
local lines = framesUnder(label, "FontString")
check(#lines == 1, "one level line under the area label")
local line = lines[1]
label.Name:SetText("Elwynn Forest")
check(line and line:IsShown() and line:GetText() == "Level 1-10", "hovering Elwynn on a continent shows its range")
local setText = label.Name.SetText

C.WorldMap.ZoneLevels = false
M:ApplyZoneLevels()
check(not line:IsShown(), "stop hides the line")
check(not M:IsHooked(label.Name, "SetText"), "the name hook is off")
label.Name:SetText("Elwynn Forest")
check(not line:IsShown(), "a new name while off shows nothing")

C.WorldMap.ZoneLevels = true
M:ApplyZoneLevels()
check(#framesUnder(label, "FontString") == 1, "a restart reuses the line")
check(label.Name.SetText == setText, "a restart does not stack a second hook")
check(line:IsShown(), "a restart labels the zone already hovered")

-- ---------------------------------------------------------------------------
-- Map reveal
-- ---------------------------------------------------------------------------

sandbox:load("Modules/WorldMap/RawMapData.lua")
M:SetupReveal()
local revealCheck = env.KKUI_MapRevealCheck
check(revealCheck ~= nil, "the map's reveal checkbox is built")
local checked
revealCheck.SetChecked = function(_, v)
	checked = v
end
C.WorldMap.Reveal = true
M:ApplyReveal()
check(checked == true, "turning reveal on from the options ticks the map's box")
C.WorldMap.Reveal = false
M:ApplyReveal()
check(checked == false, "turning it off clears the box")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
