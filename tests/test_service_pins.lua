-- World map, spirit healer and innkeeper pins: ServiceData.lua is generated
-- from Tools/service-npcs.csv, so check every entry has the shape TravelPins
-- reads, and that no spot is listed twice.

sandbox:loadCore()
sandbox:load("Modules/WorldMap/Core.lua")
sandbox:load("Modules/WorldMap/ServiceData.lua")

local data = sandbox:module("WorldMap").ServiceData
check(type(data) == "table", "ServiceData is loaded")

local KINDS = { spirit = 0, inn = 0, camp = 0 }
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
		if ok then
			KINDS[e[3]] = KINDS[e[3]] + 1
			-- Two spots of one kind closer than about a yard on the map are one.
			local key = format("%s:%d:%d", e[3], math.floor(e[1] * 200 + 0.5), math.floor(e[2] * 200 + 0.5))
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
