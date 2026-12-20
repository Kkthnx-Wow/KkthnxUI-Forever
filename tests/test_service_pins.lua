-- World map, spirit healer, innkeeper, campfire and trainer pins: ServiceData.lua is generated
-- from Tools/service-npcs.csv, so check every entry has the shape TravelPins
-- reads, and that no spot is listed twice.

sandbox:loadCore()
sandbox:load("Modules/WorldMap/Core.lua")
sandbox:load("Modules/WorldMap/ServiceData.lua")

local data = sandbox:module("WorldMap").ServiceData
check(type(data) == "table", "ServiceData is loaded")

local KINDS = { spirit = 0, inn = 0, camp = 0, trainer = 0 }
-- What a trainer teaches: a class, or a skill line with its ranks.
local CLASSES = { DRUID = 0, HUNTER = 0, MAGE = 0, PALADIN = 0, PRIEST = 0, ROGUE = 0, SHAMAN = 0, WARLOCK = 0, WARRIOR = 0 }
local ROLES = { pet = "HUNTER", demon = "WARLOCK", portal = "MAGE" }
local SKILLS = { [129] = 0, [164] = 0, [165] = 0, [171] = 0, [182] = 0, [185] = 0, [186] = 0, [197] = 0, [202] = 0, [333] = 0, [356] = 0, [393] = 0 }
local function TrainerShape(e)
	local what, low, high = e[7], e[8], e[9]
	if CLASSES[what] then
		CLASSES[what] = CLASSES[what] + 1
		return low == nil or ROLES[low] == what
	elseif SKILLS[what] then
		SKILLS[what] = SKILLS[what] + 1
		return low == nil and high == nil or (type(low) == "number" and type(high) == "number" and low >= 1 and low <= high and high <= 4)
	end
	return false
end
local FACTIONS = { A = true, H = true, N = true }
local bad, dupes, maps = {}, {}, 0

for mapID, list in pairs(data or {}) do
	maps = maps + 1
	local seen = {}
	for i, e in ipairs(list) do
		local where = mapID .. "#" .. i
		local ok = type(e[1]) == "number" and e[1] >= 0 and e[1] <= 1
			and type(e[2]) == "number" and e[2] >= 0 and e[2] <= 1
			and KINDS[e[3]] ~= nil
			and type(e[4]) == "number" and e[4] > 0
			and FACTIONS[e[5]]
			and type(e[6]) == "string" and e[6] ~= ""
			and (e[3] == "trainer" and TrainerShape(e) or e[3] ~= "trainer" and e[7] == nil)
		if ok then
			KINDS[e[3]] = KINDS[e[3]] + 1
			-- Two spots of one kind closer than about a yard on the map are one.
			local key = format("%s:%d:%d", e[3], math.floor(e[1] * 200 + 0.5), math.floor(e[2] * 200 + 0.5))
			if e[3] == "trainer" then
				-- Trainers do stand side by side, so only the same one counts.
				key = key .. ":" .. e[4] .. ":" .. e[7]
			end
			if seen[key] then
				dupes[#dupes + 1] = where
			end
			seen[key] = true
		else
			bad[#bad + 1] = where
		end
	end
end

check(#bad == 0, "every entry is { x, y, kind, npcID, faction, name }: " .. table.concat(bad, ", "))
check(#dupes == 0, "no spot is listed twice: " .. table.concat(dupes, ", "))
check(maps >= 20, "pins on at least 20 zones, got " .. maps)
-- thott.bot plus Wowhead Classic: about 90 graveyards.
check(KINDS.spirit >= 80, "at least 80 spirit healers, got " .. KINDS.spirit)
check(KINDS.inn >= 55, "at least 55 innkeepers, got " .. KINDS.inn)

-- One campfire in each of the seven starting zones.
check(KINDS.camp == 7, "seven campfires, got " .. KINDS.camp)

-- Each class and profession has trainers.
for class, count in pairs(CLASSES) do
	check(count >= 10, class .. " has at least 10 trainers, got " .. count)
end
for skill, count in pairs(SKILLS) do
	check(count >= 15, "skill line " .. skill .. " has at least 15 trainers, got " .. count)
end

-- Spirit healers serve everyone, so all are neutral.
for mapID, list in pairs(data or {}) do
	for i, e in ipairs(list) do
		if e[3] == "spirit" and e[5] ~= "N" then
			check(false, "spirit healer " .. mapID .. "#" .. i .. " is neutral")
		end
	end
end

-- Learning a spirit healer: CONFIRM_XP_LOSS records where you stand, once per
-- graveyard, and skips one the data already has.
local env = sandbox.env
local pos = { 0.5, 0.5 }
env.C_Map = env.C_Map or {}
env.C_Map.GetBestMapForUnit = function()
	return 1429 -- Elwynn Forest
end
env.C_Map.GetPlayerMapPosition = function()
	return { GetXY = function()
		return pos[1], pos[2]
	end }
end
env.KkthnxUIDB = env.KkthnxUIDB or {}
sandbox:load("Modules/WorldMap/TravelPins.lua")
local learn = sandbox:module("WorldMap").LearnSpiritHealer
check(type(learn) == "function", "LearnSpiritHealer is exposed")
if learn then
	learn()
	learn()
	local list = env.KkthnxUIDB.spiritHealers and env.KkthnxUIDB.spiritHealers[1429]
	check(list and #list == 1, "a graveyard is learned once")
	pos = { 0.394, 0.605 } -- the Elwynn healer thott.bot already has
	learn()
	check(list and #list == 1, "a healer in the data is not learned again")
end
