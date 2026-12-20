-- Fixes from the world map, skins and cooldown reviews: one player position
-- helper with a secret guard, one continent test, the smaller map leaves the
-- canvas scale to Blizzard, and the cooldown numbers option applies live but
-- waits out combat.

local env = sandbox.env
-- Set before the core loads, since it keeps its own copy of the check.
local position = { 0.25, 0.5 }
local secret = false
env.issecretvalue = function(value)
	return secret and value == position[1]
end
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

-- K.PlayerMapXY
local vector = {
	GetXY = function()
		return position[1], position[2]
	end,
}
env.C_Map = {
	GetBestMapForUnit = function()
		return 1429
	end,
	GetPlayerMapPosition = function()
		return vector
	end,
	GetMapInfo = function(id)
		return ({ [1415] = { mapType = 2 }, [1429] = { mapType = 3 } })[id]
	end,
}
env.Enum = { UIMapType = { Continent = 2, Zone = 3 } }

local mapID, x, y, pos = K.PlayerMapXY()
check(mapID == 1429 and x == 0.25 and y == 0.5 and pos == vector, "the player position comes back with its map and vector")
secret = true
check(K.PlayerMapXY() == nil, "a secret position gives nothing, so nobody does maths on it")
secret = false
position = { 0, 0 }
check(K.PlayerMapXY() == nil, "0, 0 means no position")
env.C_Map.GetPlayerMapPosition = function()
	return nil
end
check(K.PlayerMapXY() == nil, "no position vector gives nothing")

-- One continent test for travel pins and zone levels.
sandbox:load("Modules/WorldMap/Core.lua")
local WorldMap = K:GetModule("WorldMap")
check(WorldMap.IsContinent(1415) == true, "a continent map is a continent")
check(WorldMap.IsContinent(1429) == false, "a zone is not")
check(WorldMap.IsContinent(nil) == false, "no map is not a continent")

-- The smaller map scales the map frame only, never the canvas Blizzard scales.
local map = sandbox.newFrame(sandbox, "Frame", "WorldMapFrame")
env.WorldMapFrame = map
local child = sandbox.newFrame(sandbox, "Frame", nil, map)
local childScaled = false
child.SetScale = function()
	childScaled = true
end
map.ScrollContainer = { Child = child }
local mapScale
map.SetScale = function(_, value)
	mapScale = value
end
WorldMap:SetLargeWorldMap()
check(mapScale == 1, "the maximized map frame is at scale 1")
check(not childScaled, "the canvas scale is left to Blizzard")

-- Blizzard places the windowed map itself when it shrinks.
C.WorldMap.Enable, C.WorldMap.SmallerMap = true, true
C.WorldMap.Coordinates = false
map.BlackoutFrame = sandbox.newFrame(sandbox, "Frame", nil, map)
map.BlackoutFrame.Blackout = map.BlackoutFrame:CreateTexture()
local moved = false
for _, method in ipairs({ "Maximize", "Minimize", "SynchronizeDisplayState", "UpdateMaximizedSize" }) do
	map[method] = function() end
end
map.IsMaximized = function()
	return false
end
map.SetPoint = function()
	moved = true
end
WorldMap:OnEnable()
map:Minimize()
map:GetScript("OnShow")(map)
check(not moved, "the smaller map never moves the windowed map")

-- Cooldown numbers switch live, and wait for the end of combat.
local cvar = "0"
env.GetCVar = function()
	return cvar
end
env.SetCVar = function(_, value)
	cvar = tostring(value)
end
K.DB = K.DB or {}
sandbox:load("Modules/Cooldown/Core.lua")
local Cooldown = K:GetModule("Cooldown")
check(type(Cooldown.Apply) == "function", "the cooldown module has a live apply")
C.Cooldown.Enable = true
Cooldown:Apply()
check(cvar == "1", "turning it on shows the game's numbers")
C.Cooldown.Enable = false
sandbox.inCombat = true
Cooldown:Apply()
check(cvar == "1", "in combat the change waits")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(cvar == "0", "after combat the old setting comes back")

-- The options control applies live instead of asking for a reload.
K.GUI = K.GUI or {}
sandbox:load("Config/GUI/Schema.lua")
local control
for _, cat in ipairs(K.GUI.schema) do
	for _, ctl in ipairs(cat.controls or {}) do
		if ctl.path and ctl.path[1] == "Cooldown" and ctl.path[2] == "Enable" then
			control = ctl
		end
	end
end
check(control and control.apply and not control.reload, "Enable Cooldown Text applies without a reload")

-- Deleting the profile picked for the next reload leaves nothing pending, which
-- is what the profiles page now reads to clear its reload footer.
K:CreateProfile("Spare")
K:SetProfile("Spare")
check(K:GetPendingProfileName() == "Spare", "picking a profile makes it pending")
K:DeleteProfile("Spare")
check(K:GetPendingProfileName() == K:GetActiveProfileName(), "deleting it points back at the active profile")
