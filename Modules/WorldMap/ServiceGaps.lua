--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/ServiceGaps.lua
	Purpose:
		Places the trainers, innkeepers and campers our data names without a spot
		(Module.ServiceGaps in ServiceData.lua), and graveyards it lacks:
			Talk to one and its spot is kept for the account.
			With QuestieDB loaded, its public API places the rest, and trainers and
			innkeepers our data does not name. Those are read anew each session.
		Module.Services(mapID) hands out everything for a map, in the shape of
		ServiceData.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("WorldMap")

local _G = _G
local C_Map = C_Map
local UnitFactionGroup = UnitFactionGroup
local UnitGUID = UnitGUID
local abs = math.abs
local floor = math.floor
local ipairs = ipairs
local next = next
local pairs = pairs
local strsplit = strsplit
local tonumber = tonumber

local IsSecret = K.IsSecret

-- The spirit healer that stands at nearly every graveyard.
local SPIRIT_HEALER = 6491
-- Closer than this on the map is the same graveyard (as in Tools/service-pins.py).
local SAME_SPOT = 0.03

-- npcFlags of QuestieDB.
local TRAINER, INNKEEPER = 16, 128
-- NPCs looked at in one step.
local BATCH = 20

local function Entry(npcID, x, y, side)
	local gap = Module.ServiceGaps[npcID]
	return { x, y, gap[1], npcID, side, gap[2], gap[3], gap[4], gap[5] }
end

-- Learned by talking

local function Learned()
	return _G.KkthnxUIDB and _G.KkthnxUIDB.serviceSpots
end

local function Learn(trainerWindow)
	local guid = UnitGUID("npc")
	if IsSecret(guid) or not guid then
		return
	end
	local _, _, _, _, _, id = strsplit("-", guid)
	local npcID = tonumber(id)
	local gap = npcID and Module.ServiceGaps and Module.ServiceGaps[npcID]
	-- Not every cook teaches cooking, so those take the trainer's window.
	if not gap or gap.unsure and not trainerWindow then
		return
	end
	local mapID, x, y = K.PlayerMapXY()
	if not mapID or not _G.KkthnxUIDB then
		return
	end
	local faction = UnitFactionGroup("npc")
	local side
	if not IsSecret(faction) then
		side = faction == "Alliance" and "A" or faction == "Horde" and "H" or nil
	end
	_G.KkthnxUIDB.serviceSpots = _G.KkthnxUIDB.serviceSpots or {}
	_G.KkthnxUIDB.serviceSpots[npcID] = { mapID, floor(x * 10000 + 0.5) / 10000, floor(y * 10000 + 0.5) / 10000, side }
end

function Module.LearnService()
	Learn(false)
end

function Module.LearnTrainer()
	Learn(true)
end

-- QuestieDB

-- Entries by zone name, once read, and each NPC's side.
local extra, reading
local sides = {}

local function Add(zone, entry)
	extra[zone] = extra[zone] or {}
	local list = extra[zone]
	list[#list + 1] = entry
end

-- GetRaw, because Get keeps every NPC it was asked for: 4 MB for all of them.
local function HasFlag(npc, npcID, flag)
	return floor((npc.GetRaw(npcID, "npcFlags") or 0) / flag) % 2 == 1
end

local function AddPerson(npc, npcID, gap)
	local friend = npc.Get(npcID, "friendlyToFaction")
	local side = (friend == "A" or friend == "H") and friend or "N"
	sides[npcID] = side
	Module.ZoneSpots(npc.Get(npcID, "spawns"), function(zone, _, _, spots)
		for _, spot in ipairs(spots) do
			Add(zone, { spot[1] / 100, spot[2] / 100, gap[1], npcID, side, gap[2], gap[3], gap[4], gap[5] })
		end
	end)
end

local function ReadGap(npc, npcID)
	local gap = Module.ServiceGaps[npcID]
	if not gap.unsure or HasFlag(npc, npcID, TRAINER) then
		AddPerson(npc, npcID, gap)
	end
end

-- The English title of someone our data does not name says what they teach.
local function ReadStranger(npc, npcID)
	local trainer = HasFlag(npc, npcID, TRAINER)
	if not trainer and not HasFlag(npc, npcID, INNKEEPER) then
		return
	end
	local title, name = npc.GetRaw(npcID, "subName"), npc.Get(npcID, "name")
	local what = trainer and Module.ServiceTitles[title]
	if what then
		AddPerson(npc, npcID, { "trainer", name, what[1], what[2], what[3] })
	elseif title == "Innkeeper" then
		AddPerson(npc, npcID, { "inn", name })
	end
end

-- Everyone in our own data, by npcID.
local function Named()
	local named = {}
	for _, list in pairs(Module.ServiceData or {}) do
		for _, entry in ipairs(list) do
			named[entry[4]] = true
		end
	end
	return named
end

local function ReadGraveyards(npc)
	Module.ZoneSpots(npc.Get(SPIRIT_HEALER, "spawns"), function(zone, _, _, spots)
		for _, spot in ipairs(spots) do
			Add(zone, { spot[1] / 100, spot[2] / 100, "spirit", SPIRIT_HEALER, "N", L["Spirit Healer"] })
		end
	end)
end

local function StartReading(db)
	extra, reading = {}, true
	local mine, npcID = extra, nil
	local graveyards, gapsDone = false, false
	local everyone, position, named = db.Npc.GetAllIds and db.Npc.GetAllIds() or {}, 0, Named()
	Module.ReadInSteps(function()
		if extra ~= mine then
			return false
		elseif not graveyards then
			graveyards = true
			ReadGraveyards(db.Npc)
			return true
		elseif not gapsDone then
			npcID = next(Module.ServiceGaps, npcID)
			if npcID then
				ReadGap(db.Npc, npcID)
			end
			gapsDone = npcID == nil
			return true
		end
		for _ = 1, BATCH do
			position = position + 1
			local id = everyone[position]
			if not id then
				return false
			elseif not named[id] and not Module.ServiceGaps[id] then
				ReadStranger(db.Npc, id)
			end
		end
		return true
	end, function(ok)
		if extra ~= mine then
			return
		end
		reading = false
		if not ok then
			extra = {}
			Module.DropQuestieDB()
		end
		Module.RefreshTravelPins()
	end)
end

-- For the tests.
function Module.ResetServiceGaps()
	extra, reading = nil, nil
end

-- What a map shows

local function HasGraveyard(list, x, y)
	for _, entry in ipairs(list) do
		if entry[3] == "spirit" and abs(entry[1] - x) < SAME_SPOT and abs(entry[2] - y) < SAME_SPOT then
			return true
		end
	end
	return false
end

function Module.Services(mapID)
	local list = {}
	for _, entry in ipairs(Module.ServiceData and Module.ServiceData[mapID] or {}) do
		list[#list + 1] = entry
	end
	local gaps, learned = Module.ServiceGaps, Learned() or {}
	for npcID, spot in pairs(learned) do
		-- Our data may have caught up with one learned earlier.
		if spot[1] == mapID and gaps and gaps[npcID] then
			list[#list + 1] = Entry(npcID, spot[2], spot[3], spot[4] or sides[npcID] or "N")
		end
	end
	local db = gaps and Module.QuestieDB()
	if db and not extra then
		StartReading(db)
	elseif extra and not reading then
		local info = C_Map.GetMapInfo(mapID)
		for _, entry in ipairs(info and extra[info.name] or {}) do
			if entry[3] == "spirit" then
				if not HasGraveyard(list, entry[1], entry[2]) then
					list[#list + 1] = entry
				end
			elseif not learned[entry[4]] then
				list[#list + 1] = entry
			end
		end
	end
	return list
end
