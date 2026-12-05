--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Misc/LFGBoardParse.lua
	Purpose:
		Reads a chat line and decides whether it is a group post, which dungeon
		or raid it is about, and which roles it names. Used by the group board
		(LFGBoard.lua). Kept apart and free of frames so it can be tested outside
		the game.

		Dungeons come from the game's own group finder activities, so the list
		always matches what Forever has, in the client's language. On top of the
		names, the usual short forms people type (DM, SFK, LBRS) are listed by
		activity ID. Those are English, as chat in other languages uses its own.

		Wings share a parent. "SM" alone lands on Scarlet Monastery, "SM Lib" on
		the Library. The longest match wins, so a wing beats its parent.

		Some short forms name two places. "DM" alone is Deadmines for a low
		level poster and Dire Maul for a high one, "DC" the Drowned City or
		Demon Fall Canyon. Read takes a function that gives the poster's level
		and only asks it for one of these.

		Selling, boosting, summoning and guild recruiting posts often name a
		dungeon. They are dropped unless they also plainly say LFM or LFG.

		Quests. A group post that names no dungeon but carries a quest link
		("LFG [WANTED: Hogger]") goes in one Quests bucket, with the quest's
		name and level.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local gsub = string.gsub
local find = string.find
local lower = string.lower
local match = string.match
local ipairs = ipairs
local pairs = pairs
local sort = table.sort
local tonumber = tonumber
local type = type

local Parse = {}
K.LFGBoardParse = Parse

-- Short forms by GroupFinderActivity ID (Forever build 1.60.1.71139). A form
-- with a space is matched as those words in a row.
local SHORT = {
	[796] = { "wc", "wailing" },
	[797] = { "scholo", "sholo", "scholomance" },
	[798] = { "rfc", "ragefire" },
	[799] = { "dm", "vc", "deadmine", "deadmines" },
	[800] = { "sfk", "shadowfang" },
	[801] = { "bfd", "blackfathom" },
	[802] = { "stocks", "stockade", "stockades" },
	[803] = { "gnomer", "gnomeregan" },
	[804] = { "rfk", "kraul" },
	[805] = { "gy", "smgy", "sm gy", "graveyard" },
	[806] = { "rfd", "downs" },
	[807] = { "ulda", "uld", "uldaman" },
	[808] = { "zf", "zul farrak", "zulfarrak", "farrak" },
	[809] = { "mara", "maraudon", "mauradon" },
	[810] = { "st", "sunken", "sunken temple" },
	[811] = { "brd" },
	[812] = { "lbrs", "lbs", "lower spire" },
	[813] = { "dme", "dm e", "dm east", "dire maul east" },
	[814] = { "dmw", "dm w", "dm west", "dire maul west" },
	[815] = { "dmn", "dm n", "dm north", "dire maul north", "tribute" },
	[816] = { "strat live", "live strat", "live side", "strat main", "main gate" },
	[827] = { "arm", "armory", "armoury", "smarm", "sm arm", "sm armory" },
	[828] = { "cath", "cathedral", "smcath", "sm cath" },
	[829] = { "lib", "library", "smlib", "sm lib" },
	[836] = { "zg", "zul gurub", "zulgurub" },
	[837] = { "ubrs", "ubs", "upper spire" },
	[838] = { "ony", "onyxia", "onyxias" },
	[839] = { "mc", "molten core" },
	[840] = { "bwl", "blackwing" },
	[841] = { "naxx", "naxxramas" },
	[842] = { "aq20", "aq 20", "raq", "ruins of aq" },
	[843] = { "aq40", "aq 40", "taq" },
	[1603] = { "strat ud", "ud strat", "ud side", "undead strat", "strat dead", "baron", "service gate" },
	[1607] = { "dfc", "demon fall" },
	[1609] = { "kazzak" },
	[1693] = { "kara crypts", "crypts" },
	[1978] = { "shapers", "shapers terrace", "terrace" },
	[1981] = { "excavation", "dig site", "esw" },
	[1982] = { "rol", "lordaeron" },
	[1983] = { "dalaran", "dal", "cod" },
	[1985] = { "drowned", "drowned city", "dc" },
	[1710] = { "enclave" },
	[1980] = { "alcaz" },
	[1979] = { "blackmaw", "bmh" },
	[1984] = { "thanes", "hot" },
	[1986] = { "kroldok", "kds" },
}

-- Every dungeon (category 2) and raid (category 114) activity in the client's
-- data. The group finder only offers what the season has open, and on a live
-- client that list had no raids at all, but people still post for them in
-- chat. Names come from GetActivityInfoTable, so they are still the client's.
Parse.KNOWN_DUNGEONS = { 796, 797, 798, 799, 800, 801, 802, 803, 804, 805, 806, 807, 808, 809, 810, 811, 812, 813, 814, 815, 816, 827, 828, 829, 837, 1603, 1607, 1693, 1978, 1979, 1980, 1981, 1982, 1983, 1984, 1985, 1986 }
Parse.KNOWN_RAIDS = { 836, 838, 839, 840, 841, 842, 843, 1604, 1605, 1606, 1608, 1609, 1610, 1611, 1612, 1613, 1614, 1615, 1710 }

-- Short forms for a parent, keyed by any one of its wings.
local PARENT_SHORT = {
	[805] = { "sm", "scarlet", "monastery" },
	[813] = { "dire maul", "diremaul" },
	[816] = { "strat", "strath", "stratholme" },
}

-- Words that mark a post as looking for more players, or for a group. Matched
-- on the cleaned line, which is padded with a space at each end. "lf" on its
-- own is the weakest sign, so it is only tried after the rest.
local MORE = { " lfm ", " lf%dm ", " lf %dm ", " lf%d ", " lf %d ", " need ", " needs ", " lf tank", " lf heal", " lf dps", " lf more ", " looking for more ", " %d/%d " }
local GROUP = { " lfg ", " lf group ", " lf grp ", " lfgrp ", " looking for group ", " lf party ", " lfp " }
local WEAK_GROUP = " lf "

-- Services and adverts. Only the plain words below let such a post through.
local SERVICE = { " wts ", " wtb ", " selling ", " sell ", " buying ", " boost", " carry ", " carries ", " summon", " sums ", " port ", " ports ", " portal", " recruiting ", " recruit ", " gold " }
local STRONG = { " lfm ", " lf%dm ", " lf %dm ", " lfg ", " lf group ", " looking for group ", " looking for more " }

-- Short forms shared by two places: the low one is in SHORT, the high one is
-- taken from this poster level up. high is any activity ID of the place, a
-- wing standing for its parent.
local AMBIGUOUS = {
	[" dm "] = { high = 813, level = 40 }, -- Deadmines or Dire Maul
	[" dc "] = { high = 1607, level = 50 }, -- The Drowned City or Demon Fall Canyon
}

local ROLES = {
	tank = { " tank", " tnk " },
	healer = { " heal", " hps " },
	dps = { " dps", " dd ", " damage " },
}

-- Lower case, apostrophes dropped (Zul'Farrak, Onyxia's), everything that is
-- not a letter or digit turned into a space. A slash between digits is kept,
-- so "3/5" still reads as a count. Bytes above 127 are kept so other alphabets
-- survive.
function Parse.Clean(text)
	-- Escapes first, while |H and |h still differ in case.
	text = gsub(text, "|H.-|h(.-)|h", "%1")
	text = gsub(text, "|c%x%x%x%x%x%x%x%x", "")
	text = gsub(text, "|r", "")
	text = lower(text)
	text = gsub(text, "'", "")
	text = gsub(text, "(%d)/(%d)", "%1\001%2")
	text = gsub(text, "[^%w\128-\255\001]+", " ")
	text = gsub(text, "\001", "/")
	return " " .. text .. " "
end

-- The bucket key for quest posts. Its shown name is set by the board, so this
-- file stays free of locale strings.
Parse.QUESTS = "quests"
Parse.questLabel = "Quests"

-- A quest link's ID, level and name. The level is -1 for a quest that scales.
local QUEST_LINK = "|Hquest:(%d+):(%-?%d+)[^|]*|h%[(.-)%]|h"

function Parse.QuestLink(text)
	local id, level, name = match(text, QUEST_LINK)
	if not id or name == "" then
		return nil
	end
	level = tonumber(level)
	return name, (level and level > 0) and level or nil
end

-- Built by SetActivities.
local nameByID = {}
local keywords = {} -- { { text = " sfk ", bucket = key }, ... } longest first
Parse.buckets = {} -- key -> { key, name, minLevel, maxLevel, parent, raid }

local function AddKeyword(list, seen, word, bucket)
	local padded = Parse.Clean(word)
	if padded == "  " or seen[padded] then
		return
	end
	seen[padded] = true
	list[#list + 1] = { text = padded, bucket = bucket }
end

local function Widen(bucket, minLevel, maxLevel)
	if minLevel and (not bucket.minLevel or minLevel < bucket.minLevel) then
		bucket.minLevel = minLevel
	end
	if maxLevel and (not bucket.maxLevel or maxLevel > bucket.maxLevel) then
		bucket.maxLevel = maxLevel
	end
end

-- "Scarlet Monastery - Library" and "Dire Maul (East)" both name a parent.
function Parse.ParentName(name)
	return match(name, "^(.-) %- ") or match(name, "^(.-) %(")
end

-- activities: { { id, name, shortName, minLevel, maxLevel, raid }, ... }. The
-- same name listed twice (a raid with two sizes) shares one bucket.
function Parse.SetActivities(activities)
	local buckets = {}
	local list, seen = {}, {}
	nameByID = {}
	for _, activity in ipairs(activities) do
		local name = activity.name
		if type(name) == "string" and name ~= "" then
			nameByID[activity.id] = name
			local bucket = buckets[name]
			if not bucket then
				bucket = { key = name, name = name, raid = activity.raid }
				buckets[name] = bucket
			end
			Widen(bucket, activity.minLevel, activity.maxLevel)

			local parentName = Parse.ParentName(name)
			if parentName then
				local parent = buckets[parentName]
				if not parent then
					parent = { key = parentName, name = parentName, raid = activity.raid, isParent = true }
					buckets[parentName] = parent
				end
				Widen(parent, activity.minLevel, activity.maxLevel)
				bucket.parent = parentName
				AddKeyword(list, seen, parentName, parentName)
				for _, word in ipairs(PARENT_SHORT[activity.id] or {}) do
					AddKeyword(list, seen, word, parentName)
				end
				-- The wing's own part, "Library" from "Scarlet Monastery - Library".
				local wing = match(name, " %- (.+)$") or match(name, "%((.-)%)")
				if wing then
					AddKeyword(list, seen, parentName .. " " .. wing, name)
				end
			end

			AddKeyword(list, seen, name, name)
			if activity.shortName and activity.shortName ~= name then
				AddKeyword(list, seen, activity.shortName, name)
			end
			for _, word in ipairs(SHORT[activity.id] or {}) do
				AddKeyword(list, seen, word, name)
			end
		end
	end
	buckets[Parse.QUESTS] = { key = Parse.QUESTS, name = Parse.questLabel, quest = true }
	sort(list, function(a, b)
		if #a.text ~= #b.text then
			return #a.text > #b.text
		end
		return a.text < b.text
	end)
	keywords = list
	Parse.buckets = buckets
end

local function AnyPattern(text, patterns)
	for _, pattern in ipairs(patterns) do
		if find(text, pattern) then
			return true
		end
	end
	return false
end

-- The top bucket of an activity ID, or nil when the data does not have it.
local function TopOf(id)
	local name = nameByID[id]
	local bucket = name and Parse.buckets[name]
	return bucket and (bucket.parent or bucket.key) or nil
end

-- Which bucket a cleaned line is about, by the longest keyword in it. A parent
-- gives way to one of its own wings named anywhere in the line, so "Scarlet
-- Monastery cath" is the Cathedral even though the parent's name is longer.
-- levelOf, when given, is asked for the poster's level only for a bare "dm".
function Parse.FindBucket(clean, levelOf)
	local found, word
	for _, entry in ipairs(keywords) do
		if find(clean, entry.text, 1, true) then
			found, word = entry.bucket, entry.text
			break
		end
	end
	local shared = word and AMBIGUOUS[word]
	if shared and levelOf then
		local level = levelOf()
		local high = TopOf(shared.high)
		if high and type(level) == "number" and level >= shared.level then
			found = high
		end
	end
	local bucket = found and Parse.buckets[found]
	if bucket and bucket.isParent then
		for _, entry in ipairs(keywords) do
			local candidate = Parse.buckets[entry.bucket]
			if candidate and candidate.parent == found and find(clean, entry.text, 1, true) then
				return entry.bucket
			end
		end
	end
	return found
end

local roleScratch = {}

-- How many players a group post still wants. "LF1M" or "need 2" give the
-- count, "3/5" gives what the group has of its size. Nil for what is not said.
function Parse.Size(clean)
	local need = tonumber(match(clean, " lf ?(%d)m ") or match(clean, " need (%d) "))
	local have, size = match(clean, " (%d+)/(%d+) ")
	have, size = tonumber(have), tonumber(size)
	if not (have and size and size >= 2 and size <= 40 and have >= 1 and have < size) then
		have, size = nil, nil
	end
	if not need and have then
		need = size - have
	end
	if need and (need < 1 or need > 39) then
		need = nil
	end
	return need, have, size
end

-- Returns kind ("LFM" or "LFG"), bucket key and a roles table, or nil when the
-- line is not a group post for a known dungeon, raid or linked quest. For a
-- quest post the quest's name and level follow. The roles table also holds
-- need, have and size for a group post (see Parse.Size). It is reused between
-- calls, so copy what you keep.
function Parse.Read(text, levelOf)
	if type(text) ~= "string" or text == "" then
		return nil
	end
	-- Most channel lines are chatter. Every word list below holds "lf", "need",
	-- "looking" or a "/" count, so a line with none of them is turned away
	-- before the cleaning substitutions run.
	local low = lower(text)
	if not (find(low, "lf", 1, true) or find(low, "need", 1, true) or find(low, "looking", 1, true) or find(low, "/", 1, true)) then
		return nil
	end
	local clean = Parse.Clean(text)
	if AnyPattern(clean, SERVICE) and not AnyPattern(clean, STRONG) then
		return nil
	end
	local kind
	if AnyPattern(clean, MORE) then
		kind = "LFM"
	elseif AnyPattern(clean, GROUP) or find(clean, WEAK_GROUP, 1, true) then
		kind = "LFG"
	else
		return nil
	end
	local bucket = Parse.FindBucket(clean, levelOf)
	local questName, questLevel
	if not bucket then
		questName, questLevel = Parse.QuestLink(text)
		if not questName then
			return nil
		end
		bucket = Parse.QUESTS
	end
	for role, words in pairs(ROLES) do
		local hit = false
		for _, word in ipairs(words) do
			if find(clean, word, 1, true) then
				hit = true
				break
			end
		end
		roleScratch[role] = hit
	end
	if kind == "LFM" then
		roleScratch.need, roleScratch.have, roleScratch.size = Parse.Size(clean)
	else
		roleScratch.need, roleScratch.have, roleScratch.size = nil, nil, nil
	end
	return kind, bucket, roleScratch, questName, questLevel
end
