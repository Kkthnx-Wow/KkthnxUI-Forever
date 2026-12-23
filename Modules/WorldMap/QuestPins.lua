--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/WorldMap/QuestPins.lua
	Purpose:
		Which quests you can pick up on a map, for the quest pins that
		TravelPins.lua draws:
			Module.QuestPins(mapID, side)   the pins, givers close together shared
			Module.QuestTitle(questID)      its title, or nil until the game sends it
			Module.ResetQuestPins()         forgets what was read

		Givers and requirements come from QuestPinData.lua, which players
		recorded, so it lacks givers nobody visited and some requirements. With
		QuestieDB loaded, its public API fills both: its rules for a quest
		replace ours, and missing givers are read in small steps after the map
		first asks. Nothing of it is kept.

		Stands aside while Questie draws available quests itself.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("WorldMap")

local _G = _G
local C_Map = C_Map
local GetProfessionInfo = _G.GetProfessionInfo
local GetProfessions = _G.GetProfessions
local UnitClass = UnitClass
local UnitLevel = UnitLevel
local UnitRace = UnitRace
local abs = math.abs
local floor = math.floor
local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tonumber = tonumber
local tostring = tostring

-- Closer than this on the map, givers share a pin (as in TravelPins.lua).
local TOGETHER_X, TOGETHER_Y = 0.03, 0.043
-- Races above this ID are the Skyborne, one of each side.
local LAST_OLD_RACE = 8
-- Holidays and one-time events, as QuestSort IDs.
local EVENT_SORTS = { [22] = true, [344] = true, [364] = true, [365] = true, [366] = true, [368] = true, [369] = true, [641] = true }

-- Spells of a profession's specialists by skill line: Gnomish and Goblin Engineer.
local SPECIALISTS = { [202] = { 20219, 20222 } }

-- The player

local player = {}

local function ReadPlayer(side)
	player.side = side
	player.level = UnitLevel("player")
	local _, class, classID = UnitClass("player")
	player.class, player.classID = class, classID
	local _, _, raceID = UnitRace("player")
	player.raceID = raceID or 0
	local range = _G.UnitQuestTrivialLevelRange
	player.lowest = range and player.level - range("player") or 0
	player.skills = {}
	if GetProfessions and GetProfessionInfo then
		local slots = { GetProfessions() }
		for slot = 1, 7 do
			if slots[slot] then
				local _, _, rank, _, _, _, line = GetProfessionInfo(slots[slot])
				if line then
					player.skills[line] = rank or 0
				end
			end
		end
	end
end

local function Done(questID)
	return C_QuestLog.IsQuestFlaggedCompleted(questID)
end

local function Active(questID)
	return C_QuestLog.IsOnQuest(questID)
end

local function DoneOrActive(questID)
	return Done(questID) or Active(questID)
end

-- Our own data

-- "1,2,3" as a list, "-" as nothing.
local function Numbers(text)
	if text == "-" then
		return
	end
	local list = {}
	for number in text:gmatch("%d+") do
		list[#list + 1] = tonumber(number)
	end
	return list
end

-- The last map read. Coming back to a map reads it again, which is quick.
local parsedMap, parsed

local function Givers(mapID)
	if parsedMap == mapID then
		return parsed
	end
	parsedMap, parsed = mapID, {}
	local giver
	for line in ((Module.QuestGivers and Module.QuestGivers[mapID]) or ""):gmatch("[^\n]+") do
		local x, y, side, name = line:match("^@(%S+) (%S+) (%u) (.+)$")
		if x then
			giver = { x = tonumber(x), y = tonumber(y), side = side, name = name ~= "?" and name or L["Available Quests"], quests = {} }
			parsed[#parsed + 1] = giver
		else
			local id, needs, level, races, skill, following, after, maybe = line:match("^(%d+) (%d+) (%d+) (%S+) (%S+) (%d+) (%S+) (%S+)$")
			if id then
				giver.quests[#giver.quests + 1] = {
					id = tonumber(id),
					needs = tonumber(needs),
					level = tonumber(level),
					races = races,
					skill = skill,
					following = tonumber(following),
					after = Numbers(after),
					maybe = Numbers(maybe),
				}
			end
		end
	end
	return parsed
end

local function RaceFits(races)
	if races == "*" then
		return true
	elseif races == "A" or races == "H" then
		return races == player.side
	end
	local mine = player.raceID <= LAST_OLD_RACE and tostring(player.raceID) or player.side:lower()
	return races:find(mine, 1, true) ~= nil
end

local function SkillFits(skill)
	if skill == "*" or skill == player.class then
		return true
	end
	local line = tonumber(skill)
	return line ~= nil and player.skills[line] ~= nil
end

local function AnyDone(list)
	for _, questID in ipairs(list) do
		if Done(questID) then
			return true
		end
	end
	return false
end

-- Returns whether you can take it, and whether that is unsure.
local function OurRules(quest)
	if quest.needs > player.level or not RaceFits(quest.races) or not SkillFits(quest.skill) then
		return false
	end
	if quest.following > 0 and DoneOrActive(quest.following) then
		return false
	end
	if quest.after and not AnyDone(quest.after) then
		return false
	end
	for _, questID in ipairs(quest.maybe or {}) do
		if not Done(questID) then
			return true, true
		end
	end
	return true
end

-- QuestieDB

-- The library while a map is drawn or read, false without one.
local db
-- Its givers by zone name, and whether they are being read.
local extra, reading

local function Bit(mask, bit)
	return floor(mask / 2 ^ bit) % 2 == 1
end

local function Set(value)
	return value ~= nil and value ~= 0
end

-- What never changes for this character.
local function Yours(questID)
	local get = db.Quest.Get
	local races = get(questID, "requiredRaces")
	if Set(races) then
		local bit = player.raceID - 1
		if player.raceID > LAST_OLD_RACE then
			bit = player.side == "A" and 32 or 33
		end
		if not Bit(races, bit) then
			return false
		end
	end
	local classes = get(questID, "requiredClasses")
	return not Set(classes) or Bit(classes, player.classID - 1)
end

local function StandingFits(need, atLeast)
	if not need then
		return true
	end
	local faction = _G.C_Reputation and _G.C_Reputation.GetFactionDataByID(need[1])
	local standing = faction and faction.currentStanding or 0
	if atLeast then
		return standing >= need[2]
	end
	return standing < need[2]
end

local function KnowsSpell(spellID)
	return _G.C_SpellBook ~= nil and _G.C_SpellBook.IsSpellKnown(spellID)
end

-- A specialist's spell must be known. A skill line instead means a quest for
-- those who have not chosen yet.
local function SpecialtyFits(special)
	if not Set(special) then
		return true
	elseif not SPECIALISTS[special] then
		return KnowsSpell(special)
	end
	for _, spellID in ipairs(SPECIALISTS[special]) do
		if KnowsSpell(spellID) then
			return false
		end
	end
	return true
end

-- Every quest in the list must be done, or one that rules it out. A negative
-- number allows no stand-in.
local function GroupDone(list)
	for _, questID in ipairs(list) do
		if not Done(abs(questID)) then
			local others = questID > 0 and db.Quest.Get(questID, "exclusiveTo")
			if not others or not AnyDone(others) then
				return false
			end
		end
	end
	return true
end

local function ChainFits(questID)
	local get = db.Quest.Get
	local any = get(questID, "preQuestSingle")
	if any then
		if not AnyDone(any) then
			return false
		end
	else
		local all = get(questID, "preQuestGroup")
		if all and not GroupDone(all) then
			return false
		end
	end
	for _, field in ipairs({ "nextQuestInChain", "breadcrumbForQuestId" }) do
		local other = get(questID, field)
		if Set(other) and DoneOrActive(other) then
			return false
		end
	end
	for _, other in ipairs(get(questID, "exclusiveTo") or {}) do
		if DoneOrActive(other) then
			return false
		end
	end
	for _, other in ipairs(get(questID, "breadcrumbs") or {}) do
		if Active(other) then
			return false
		end
	end
	local parent, blocker = get(questID, "parentQuest"), get(questID, "disabledByQuest")
	if Set(parent) and not Active(parent) or Set(blocker) and Active(blocker) then
		return false
	end
	local starts, ends = get(questID, "availableStartingWith"), get(questID, "availableUntilCompleted")
	return not (Set(starts) and not DoneOrActive(starts) or Set(ends) and Done(ends))
end

local function TheirRules(questID)
	local get = db.Quest.Get
	if (get(questID, "requiredLevel") or 0) > player.level or not Yours(questID) then
		return false
	end
	local highest = get(questID, "requiredMaxLevel")
	if Set(highest) and player.level > highest then
		return false
	end
	-- A repeatable quest never counts as done, so its pin would stay forever.
	if (get(questID, "specialFlags") or 0) % 2 == 1 then
		return false
	end
	local skill = get(questID, "requiredSkill")
	if skill and (player.skills[skill[1]] or -1) < skill[2] then
		return false
	end
	if not StandingFits(get(questID, "requiredMinRep"), true) or not StandingFits(get(questID, "requiredMaxRep"), false) then
		return false
	end
	local spell = get(questID, "requiredSpell")
	if Set(spell) and KnowsSpell(abs(spell)) ~= (spell > 0) or not SpecialtyFits(get(questID, "requiredSpecialization")) then
		return false
	end
	return ChainFits(questID)
end

-- Filed under each zone the givers stand in.
local function ReadQuest(questID)
	if not db.Quest.Exists(questID) or not Yours(questID) or EVENT_SORTS[-(db.Quest.Get(questID, "zoneOrSort") or 0)] then
		return
	end
	local starters = db.Quest.Get(questID, "startedBy") or {}
	for kind, entity in ipairs({ db.Npc, db.Object }) do
		for _, id in pairs(starters[kind] or {}) do
			Module.ZoneSpots(entity.Get(id, "spawns"), function(zone, x, y)
				extra[zone] = extra[zone] or {}
				local list = extra[zone]
				list[#list + 1] = { x = x, y = y, entity = entity, id = id, quest = questID }
			end)
		end
	end
end

local function StartReading()
	extra, reading = {}, true
	local mine = extra
	local nextStep, questID = (Module.OpenQuests or ""):gmatch("%d+"), 0
	Module.ReadInSteps(function()
		local step = extra == mine and nextStep()
		if not step then
			return false
		end
		questID = questID + tonumber(step)
		ReadQuest(questID)
		return true
	end, function(ok)
		-- Reset while it was reading.
		if extra ~= mine then
			return
		end
		reading = false
		if not ok then
			-- Not the QuestieDB we know, so go on without it.
			extra = {}
			Module.DropQuestieDB()
		end
		Module.RefreshTravelPins()
	end)
end

-- For the tests.
function Module.ResetQuestPins()
	extra, reading, parsedMap, parsed = nil, nil, nil, nil
end

-- Pins

local function QuestieDraws()
	local questie = _G.Questie
	local profile = questie and questie.db and questie.db.profile
	return profile and profile.enabled and profile.enableMapIcons and profile.enableAvailable
end

-- Quests the game pins on this map itself. It holds back low-level ones unless
-- they are tracked, local stories by an option of its own, and those of other
-- maps.
local function GameOffers(mapID)
	local found = {}
	local minimap = _G.C_Minimap
	local lowLevel = minimap and minimap.IsTrackingHiddenQuests and minimap.IsTrackingHiddenQuests()
	local lines = _G.C_QuestLine and _G.C_QuestLine.GetAvailableQuestLines
	for _, line in ipairs(lines and lines(mapID) or {}) do
		local start = line.startMapID
		local here = not start or start == mapID or _G.MapUtil.IsChildMapCached(start, mapID)
		if line.questID and here and not line.isLocalStory and (lowLevel or not line.isHidden) then
			found[line.questID] = true
		end
	end
	return found
end

local function Wanted(questID, level)
	if C.WorldMap.TravelQuestsNew and not K.IsForeverQuest(questID) then
		return false
	end
	if not C.WorldMap.TravelQuestsLow and level > 0 and level < player.lowest then
		return false
	end
	return not DoneOrActive(questID)
end

local function AddToPins(groups, x, y, giver)
	local group
	for _, other in ipairs(groups) do
		if abs(other.x - x) < TOGETHER_X and abs(other.y - y) < TOGETHER_Y then
			group = other
			break
		end
	end
	if not group then
		group = { x = x, y = y, count = 0, givers = {}, listed = {} }
		groups[#groups + 1] = group
	end
	-- Two givers side by side may offer the same quest.
	local quests = {}
	for _, quest in ipairs(giver.quests) do
		if not group.listed[quest.id] then
			group.listed[quest.id] = true
			quests[#quests + 1] = quest
			group.count = group.count + 1
			group.new = group.new or K.IsForeverQuest(quest.id)
		end
	end
	if #quests > 0 then
		giver.quests = quests
		group.givers[#group.givers + 1] = giver
	end
end

local function AddOurs(groups, mapID, offers)
	for _, giver in ipairs(Givers(mapID)) do
		if giver.side == "N" or giver.side == player.side then
			local quests = {}
			for _, quest in ipairs(giver.quests) do
				if not offers[quest.id] and Wanted(quest.id, quest.level) then
					local fits, unsure
					if db and db.Quest.Exists(quest.id) then
						fits = TheirRules(quest.id)
					else
						fits, unsure = OurRules(quest)
					end
					if fits then
						quests[#quests + 1] = { id = quest.id, level = quest.level, unsure = unsure }
					end
				end
			end
			if #quests > 0 then
				AddToPins(groups, giver.x, giver.y, { name = giver.name, quests = quests })
			end
		end
	end
end

local function AddTheirs(groups, mapID, offers)
	local info = C_Map.GetMapInfo(mapID)
	local byGiver, order = {}, {}
	for _, spot in ipairs(info and extra[info.name] or {}) do
		local questID = spot.quest
		local level = db.Quest.Get(questID, "questLevel") or 0
		if not offers[questID] and Wanted(questID, level) then
			local friend = spot.entity == db.Npc and db.Npc.Get(spot.id, "friendlyToFaction")
			if (not friend or friend:find(player.side, 1, true)) and TheirRules(questID) then
				local key = (spot.entity == db.Npc and "n" or "o") .. spot.id
				local giver = byGiver[key]
				if not giver then
					giver = { name = spot.entity.Get(spot.id, "name") or "", quests = {}, x = spot.x, y = spot.y }
					byGiver[key] = giver
					order[#order + 1] = giver
				end
				giver.quests[#giver.quests + 1] = { id = questID, level = level }
			end
		end
	end
	for _, giver in ipairs(order) do
		AddToPins(groups, giver.x, giver.y, giver)
	end
end

local function AddAll(groups, mapID, offers)
	AddOurs(groups, mapID, offers)
	if db then
		if not extra then
			StartReading()
		elseif not reading then
			AddTheirs(groups, mapID, offers)
		end
	end
end

-- Returns { x, y, count, new, givers = { { name, quests = { { id, level, unsure
-- } } } } } for each pin. side is "A" or "H".
function Module.QuestPins(mapID, side)
	local groups = {}
	if QuestieDraws() then
		return groups
	end
	ReadPlayer(side)
	local offers = GameOffers(mapID)
	db = Module.QuestieDB()
	if db and not pcall(AddAll, groups, mapID, offers) then
		-- Not the QuestieDB we know, so go on without it.
		Module.DropQuestieDB()
		db, groups = false, {}
	end
	if not db then
		AddAll(groups, mapID, offers)
	end
	return groups
end

-- Titles asked for this session. The game also answers for a quest the server
-- does not have, so asking again on each answer would never end.
local asked = {}

function Module.QuestTitle(questID)
	local title = C_QuestLog.GetTitleForQuestID(questID)
	if title and title ~= "" then
		return title
	end
	if not asked[questID] then
		asked[questID] = true
		C_QuestLog.RequestLoadQuestByID(questID)
	end
	local lib = Module.QuestieDB()
	return lib and lib.Quest.Get(questID, "name") or nil
end
