--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/QuestieData.lua
	Purpose:
		The one way the map pins reach QuestieDB, for what their own data lacks
		(QuestPins.lua, ServiceGaps.lua). Read through its public API, and nothing
		of it is kept.
			Module.QuestieDB()              its library, or false
			Module.DropQuestieDB()          go on without it, after an error
			Module.ReadInSteps(step, done)  calls step() until it returns false,
			                                a little each frame, then done(ok)
			Module.ZoneSpots(spawns, use)   use(zone name, x, y) for the first spot
			                                of each zone
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("WorldMap")

local _G = _G
local C_Map = C_Map
local C_Timer_After = C_Timer.After
local debugprofilestop = debugprofilestop
local pairs = pairs
local pcall = pcall
local type = type

-- The contract version this was written for.
local CONTRACT = 7
-- Milliseconds a frame.
local BUDGET = 2

-- nil until asked, false without a usable one.
local db

function Module.QuestieDB()
	if db == nil then
		db = false
		if type(_G.GetLibQuestieDB) == "function" then
			local ok, lib = pcall(_G.GetLibQuestieDB, CONTRACT, "KkthnxUI", function() end)
			if ok and type(lib) == "table" and lib.Quest and lib.Npc and lib.Object then
				db = lib
			end
		end
	end
	return db
end

function Module.DropQuestieDB()
	db = false
end

-- For the tests.
function Module.ResetQuestieDB()
	db = nil
end

function Module.ReadInSteps(step, done)
	local function Slice()
		local start = debugprofilestop()
		repeat
			local ok, more = pcall(step)
			if not ok or not more then
				done(ok)
				return
			end
		until debugprofilestop() - start > BUDGET
		C_Timer_After(0, Slice)
	end
	C_Timer_After(0, Slice)
end

-- Zone names by area ID. The game names a zone and its map alike, so the name
-- stands in for a table of which map shows which area.
local zones = {}

function Module.ZoneSpots(spawns, use)
	for area, spots in pairs(spawns or {}) do
		local spot = spots[1]
		-- A spot inside an instance is -1, -1.
		if spot and spot[1] > 0 and spot[2] > 0 then
			local zone = zones[area]
			if zone == nil then
				zone = C_Map.GetAreaInfo(area) or false
				zones[area] = zone
			end
			if zone then
				use(zone, spot[1] / 100, spot[2] / 100, spots)
			end
		end
	end
end
