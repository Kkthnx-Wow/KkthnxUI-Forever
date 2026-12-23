--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/UnitFrames/AuraWatchList.lua
	Purpose:
		What the corner Aura Watch on party and raid frames tracks: the list each
		class starts with, keyed by class and spell ID, and the text the player's own
		list is saved as.

		Entry fields:
			corner - "TOPLEFT" | "TOPRIGHT" | "BOTTOMLEFT" | "BOTTOMRIGHT" | "CENTER"
			color  - dot color {r, g, b} (dot style only)
			style  - "dot" (default) or "icon" (shows the spell icon and its swipe)
			mine   - true to only light up when the aura is ours
			debuff - true for a harmful aura, which is looked up under HARMFUL
			ids    - every ID the aura can have, for the game to match (below).
			         Left out when the key is the only one

		Every rank has its own ID. The game draws the dots and goes by ID, so a buff
		lists all of its ranks. Debuffs are read by the element, which matches every
		rank by the spell's name.

		Every key is a spell the class learns in the Forever 1.60.1.71346 data
		(SkillLineAbility), checked 2026-12-13. Earth Shield is out, as no class
		learns it. Lifebloom, Atonement and the Beacons are not in the game.
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local format = string.format
local ipairs, pairs = ipairs, pairs
local tonumber, type = tonumber, type

local GREEN = { 0.4, 0.85, 0.4 }
local BLUE = { 0.4, 0.7, 1 }
local GOLD = { 0.95, 0.75, 0.35 }
local PINK = { 0.95, 0.5, 0.75 }
local TEAL = { 0.35, 0.85, 0.8 }

K.AuraWatchList = {
	DRUID = {
		[774] = { corner = "TOPLEFT", color = GREEN, mine = true, ids = { 774, 1058, 1430, 2090, 2091, 3627, 8910, 9839, 9840, 9841, 25299 } }, -- Rejuvenation
		[8936] = { corner = "TOPRIGHT", color = GOLD, mine = true, ids = { 8936, 8938, 8939, 8940, 8941, 9750, 9856, 9857, 9858 } }, -- Regrowth
		[2893] = { corner = "BOTTOMLEFT", color = TEAL, mine = true }, -- Abolish Poison
		[29166] = { corner = "BOTTOMRIGHT", color = BLUE }, -- Innervate
		[1238214] = { corner = "CENTER", color = PINK, mine = true, ids = { 408120, 1238214, 1238215 } }, -- Wild Growth
	},
	PRIEST = {
		[139] = { corner = "TOPLEFT", color = GREEN, mine = true, ids = { 139, 6074, 6075, 6076, 6077, 6078, 10927, 10928, 10929, 25315, 425268, 425269, 425270, 425271, 425272, 425273, 425274, 425275, 425276, 425277 } }, -- Renew
		[17] = { corner = "TOPRIGHT", color = GOLD, ids = { 17, 592, 600, 3747, 6065, 6066, 10898, 10899, 10900, 10901 } }, -- Power Word: Shield, any priest's
		[6346] = { corner = "BOTTOMLEFT", color = BLUE }, -- Fear Ward
		[6788] = { corner = "BOTTOMRIGHT", color = PINK, debuff = true }, -- Weakened Soul, no shield yet
		[1240826] = { corner = "CENTER", color = TEAL, mine = true, ids = { 401859, 401877, 1240826, 1240827, 1240848, 1240849 } }, -- Prayer of Mending
	},
	SHAMAN = {
		[1239242] = { corner = "TOPLEFT", color = GREEN, mine = true, ids = { 408521, 1239242, 1239243 } }, -- Riptide
		[16177] = { corner = "TOPRIGHT", color = TEAL, mine = true }, -- Ancestral Fortitude
	},
	PALADIN = {
		[1022] = { corner = "TOPLEFT", color = GOLD, ids = { 1022, 5599, 10278 } }, -- Blessing of Protection
		[1044] = { corner = "TOPRIGHT", color = TEAL }, -- Blessing of Freedom
		[6940] = { corner = "BOTTOMLEFT", color = PINK, mine = true, ids = { 6940, 20729 } }, -- Blessing of Sacrifice
		[1310911] = { corner = "BOTTOMRIGHT", color = GREEN, mine = true, ids = { 1310909, 1310910, 1310911, 1311590, 1311593, 1311594, 1311595, 1311597, 1311599 } }, -- Light's Vigil
		[1328548] = { corner = "CENTER", color = BLUE, mine = true }, -- Oath of Light
	},
	MAGE = {
		[1008] = { corner = "TOPLEFT", color = BLUE, mine = true, ids = { 1008, 8455, 10169, 10170 } }, -- Amplify Magic
		[604] = { corner = "TOPRIGHT", color = TEAL, mine = true, ids = { 604, 8450, 8451, 10173, 10174 } }, -- Dampen Magic
	},
	WARLOCK = {
		[20707] = { corner = "TOPLEFT", color = PINK, ids = { 20707, 20762, 20763, 20764, 20765 } }, -- Soulstone Resurrection
	},
}

-- The player's own list

-- Saved per class as text, "spell:corner:color:mine" for each entry, so
-- profiles and their export carry it. An empty setting is the list above, later
-- changes included. A list emptied on purpose is "none".

local PLACES = { "TOPLEFT", "TOPRIGHT", "BOTTOMLEFT", "BOTTOMRIGHT", "CENTER" }
local PLACE_ORDER = {}
for index, place in ipairs(PLACES) do
	PLACE_ORDER[place] = index
end
K.AURA_WATCH_PLACES = PLACES
-- Every entry is a button on every group frame.
K.AURA_WATCH_MAX = 12

local EMPTY = "none"

-- The key and entry of a spell in the lists above, by any of its ranks.
function K.KnownAuraWatch(id)
	for _, list in pairs(K.AuraWatchList) do
		for key, entry in pairs(list) do
			if key == id then
				return key, entry
			end
			for _, rank in ipairs(entry.ids or {}) do
				if rank == id then
					return key, entry
				end
			end
		end
	end
end

function K.NewAuraWatch(id, corner, color, mine)
	local key, known = K.KnownAuraWatch(id)
	return {
		id = key or id,
		corner = corner,
		color = color,
		mine = mine,
		debuff = known and known.debuff,
		style = known and known.style,
		ids = known and known.ids,
	}
end

local function BuiltIn()
	local list = {}
	for id, entry in pairs(K.AuraWatchList[K.Class] or {}) do
		local color = entry.color
		list[#list + 1] = K.NewAuraWatch(id, entry.corner, { color[1], color[2], color[3] }, entry.mine)
	end
	table.sort(list, function(a, b)
		if a.corner ~= b.corner then
			return PLACE_ORDER[a.corner] < PLACE_ORDER[b.corner]
		end
		return a.id < b.id
	end)
	return list
end

function K.ReadAuraWatch(text)
	if text == EMPTY then
		return {}
	end
	if type(text) ~= "string" or text == "" then
		return BuiltIn()
	end
	local list, seen = {}, {}
	for id, corner, r, g, b, mine in text:gmatch("(%d+):(%u+):(%x%x)(%x%x)(%x%x):([01])") do
		id = tonumber(id)
		if PLACE_ORDER[corner] and K.IsSpellID(id) and #list < K.AURA_WATCH_MAX then
			local entry = K.NewAuraWatch(id, corner, { tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255 }, mine == "1")
			if not seen[entry.id] then
				seen[entry.id] = true
				list[#list + 1] = entry
			end
		end
	end
	return list
end

local function Join(list)
	local out = {}
	for index, entry in ipairs(list) do
		local color = entry.color
		out[index] = format("%d:%s:%02x%02x%02x:%d", entry.id, entry.corner, K.Round(color[1] * 255), K.Round(color[2] * 255), K.Round(color[3] * 255), entry.mine and 1 or 0)
	end
	return table.concat(out, ", ")
end

function K.WriteAuraWatch(list)
	if #list == 0 then
		return EMPTY
	end
	local text = Join(list)
	-- The class's own list is saved as an empty setting.
	return text ~= Join(BuiltIn()) and text or ""
end

-- Cached, as every group frame asks for it while it is built.
local lastText, lastList
function K.GetAuraWatch()
	local text = C.Unitframe.AuraWatchDots[K.Class] or ""
	if text ~= lastText then
		lastText, lastList = text, K.ReadAuraWatch(text)
	end
	return lastList
end
