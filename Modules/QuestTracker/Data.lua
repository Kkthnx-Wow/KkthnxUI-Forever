--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QuestTracker/Data.lua
	Purpose:
		Turns the game's list of tracked quests into records and puts them in
		order. Nothing here draws or changes what is tracked. One record per quest is
		kept and filled again on each pass, so a quest log update makes no tables.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QuestTracker")

local _G = _G
local ipairs, pairs = ipairs, pairs
local max, min = math.max, math.min
local floor, sqrt = math.floor, math.sqrt
local huge = math.huge
local format = string.format
local match, find, gsub = string.match, string.find, string.gsub
local sort = table.sort
local type = type
local wipe = wipe

local C_Item = C_Item
local C_Map = C_Map
local C_PlayerInfo = C_PlayerInfo
local C_QuestLog = C_QuestLog
local C_SuperTrack = C_SuperTrack
local Enum = Enum
local GetMoney = GetMoney
local GetProfessionInfo = GetProfessionInfo
local GetProfessions = GetProfessions
local GetQuestLogSpecialItemInfo = GetQuestLogSpecialItemInfo
local GetRealZoneText = GetRealZoneText
local GetTime = GetTime
local UnitClass = UnitClass

local IsSecret = K.IsSecret

-- By distance, a quest moves up only when it is this much nearer than the one above
-- it, or two at the same range would trade places while you walk. Compared squared,
-- so 0.72 is about 15 percent of the distance.
local NEARER = 0.72

local NONE = {}
local ALL = {} -- the key of the one group when zones are off
local records = {} -- questID -> record
local list = {} -- the tracked quests, in the game's order
local groups = {}
local groupPool = {}
local groupOf = {}
local timers = {}
local wantsMoney = false -- a tracked quest still needs coin

-- Objectives

-- Splits "3/8 Boar Meat" or "Boar Meat: 3/8" into the name and the count. Text
-- without a count comes back whole. So does text with a plural code, which needs
-- the number in front of it to pick the right word.
function Module.SplitObjective(text, have, need)
	if not need or need <= 0 or find(text, "|4", 1, true) then
		return text
	end
	local label = match(text, "^%s*%d+%s*/%s*%d+%s+(.+)$") or match(text, "^(.-)%s*:%s*%d+%s*/%s*%d+%s*$") or match(text, "^(.-)%s*：%s*%d+%s*/%s*%d+%s*$")
	if not label or label == "" then
		return text
	end
	return label, format("%d/%d", have, need)
end

local function NextLine(record, count)
	local line = record.lines[count]
	if not line then
		line = {}
		record.lines[count] = line
	end
	return line
end

-- The step to do next gives the quest its icon. An object is a place to visit or
-- a thing to use there, so it gets the pin.
local STEP_ICON = {
	monster = "quest-kill",
	item = "quest-collect",
	object = "quest-explore",
	event = "quest-explore",
}

-- The game logs "Find Mankrik's Wife" as a monster, like a kill, but only a kill
-- has the word for slain in its text. The word is what the game's own kill line
-- holds besides the name and the count, so it is right in every language.
local function SlainWord()
	local line = _G.QUEST_MONSTERS_KILLED
	if type(line) ~= "string" then
		return nil
	end
	line = gsub(gsub(line, "%%%d*%$?[sd]", ""), "：", "")
	return match(line, "^[%s:/]*(.-)[%s:/]*$")
end
local slain = SlainWord()
local slainSeen = false -- the log is known to use the word, so its absence counts

local function StepIcon(kind, text, need)
	if kind == "monster" and slain and slain ~= "" then
		if find(text, slain, 1, true) then
			slainSeen = true
		elseif slainSeen and need == 1 then
			return "quest-talk"
		end
	end
	return STEP_ICON[kind]
end

-- Moved means progress. A text can change alone when the client learns an item's
-- name after login, and a count can fall when a quest goes on to its next step or
-- an item is used up.
local function SetProgress(line, isNew, have, done)
	line.moved = not isNew and line.have ~= nil and ((have or 0) > line.have or (done and not line.done))
	line.have, line.done = have or 0, done
end

-- Some quests ask for coin, which is not one of their objectives.
local function ReadMoney(record, count)
	local need = C_QuestLog.GetRequiredMoney and C_QuestLog.GetRequiredMoney(record.id) or 0
	local have = GetMoney()
	if IsSecret(need) or IsSecret(have) or need <= 0 then
		return count
	end
	wantsMoney = true
	if have >= need then
		return count
	end
	count = count + 1
	local line = NextLine(record, count)
	SetProgress(line, true, 0, false)
	line.raw = nil
	line.text, line.count = format("%s / %s", K.CoinString(have), K.CoinString(need)), nil
	line.share = 0
	return count
end

local function ReadObjectives(record, isNew)
	local objectives = C_QuestLog.GetQuestObjectives(record.id)
	local count = 0
	record.step = nil
	for _, objective in ipairs(objectives or NONE) do
		local text, have, need = objective.text, objective.numFulfilled, objective.numRequired
		if type(text) == "string" and not IsSecret(text) and text ~= "" and not IsSecret(have) and not IsSecret(need) then
			count = count + 1
			local line = NextLine(record, count)
			SetProgress(line, isNew, have, objective.finished and true or false)
			if line.raw ~= text then
				line.raw = text
				line.text, line.count = Module.SplitObjective(text, have, need)
			end
			local kind = objective.type
			if type(kind) == "string" and not IsSecret(kind) then
				local icon = StepIcon(kind, text, need)
				if not line.done then
					record.step = record.step or icon
				end
			end
			line.share = (need and need > 0) and max(0, min(1, have / need)) or 0
		end
	end
	if not record.complete then
		count = ReadMoney(record, count)
	end
	for index = count + 1, #record.lines do
		record.lines[index] = nil
	end
	record.numLines = count
end

-- Records

-- The heading the quest log files the quest under, the zone for most.
local function ReadZone(questID)
	local index = C_QuestLog.GetHeaderIndexForQuest(questID)
	local info = index and C_QuestLog.GetInfo(index)
	return info and info.title
end

-- The game's own rule: a finished quest keeps its usable item only when the quest
-- says so.
local function FindItem(record, index)
	if not index or not GetQuestLogSpecialItemInfo then
		return nil
	end
	local link, _, _, showWhenComplete = GetQuestLogSpecialItemInfo(index)
	if link and (showWhenComplete or not record.complete) and C_Item.GetItemCount(link) > 0 then
		return link
	end
end

local function ReadItem(record)
	record.logIndex = C_QuestLog.GetLogIndexForQuestID(record.id)
	record.item = FindItem(record, record.logIndex)
end

-- Whether a bag change brought or took the item of a tracked quest.
function Module:ItemsChanged()
	for questID, record in pairs(records) do
		if FindItem(record, C_QuestLog.GetLogIndexForQuestID(questID)) ~= record.item then
			return true
		end
	end
	return false
end

function Module:WantsMoney()
	return wantsMoney
end

-- Whether a timed quest has no row on screen: not tracked, in a folded zone, or
-- waiting for the end of a fight. A tracker hidden in an instance hides the
-- game's timer box with it.
function Module:HasLooseTimer()
	if self.hiddenHere then
		return false
	end
	for questID in pairs(timers) do
		if not self:HasRow(questID) then
			return true
		end
	end
	return false
end

local TAG_ICON = {
	[Enum.QuestTag.Group] = "quest-group",
	[Enum.QuestTag.PvP] = "quest-pvp",
	[Enum.QuestTag.Raid] = "quest-raid",
	[Enum.QuestTag.Raid10] = "quest-raid",
	[Enum.QuestTag.Raid25] = "quest-raid",
	[Enum.QuestTag.Dungeon] = "quest-dungeon",
	[Enum.QuestTag.Heroic] = "quest-dungeon",
}

-- The log files class and profession quests under the name of the class or the
-- profession in place of a zone.
local function HeadingIcon(zone)
	-- Some languages have two forms of a class, and the log may use either.
	local name, file = UnitClass("player")
	local male, female = _G.LOCALIZED_CLASS_NAMES_MALE, _G.LOCALIZED_CLASS_NAMES_FEMALE
	if zone == name or (male and zone == male[file]) or (female and zone == female[file]) then
		return "quest-class"
	end
	local slots = { GetProfessions() }
	for slot = 1, 7 do
		if slots[slot] and GetProfessionInfo(slots[slot]) == zone then
			return "quest-profession"
		end
	end
end

-- The kind never changes, so it is asked once.
local function ReadKind(record)
	if record.kindKnown or not record.zone or not record.logIndex then
		return
	end
	record.kindKnown = true
	local tag = C_QuestLog.GetQuestTagInfo(record.id)
	local info = C_QuestLog.GetInfo(record.logIndex)
	local often = info and info.frequency
	-- stylua: ignore
	record.kind = (tag and TAG_ICON[tag.tagID])
		or (record.elite and "quest-group")
		or HeadingIcon(record.zone)
		or ((often == Enum.QuestFrequency.Daily or often == Enum.QuestFrequency.Weekly) and "quest-repeat")
		or nil
end

-- How the quest stands, then what kind it is, then what to do next.
function Module.QuestIcon(record)
	if record.failed then
		return "quest-failed"
	elseif record.complete then
		return "quest-ready"
	elseif record.ends then
		return "quest-timed"
	end
	return record.kind or record.step or (record.numLines == 0 and "quest-delivery") or "quest-normal"
end

-- Where to go with a finished quest, or that a click ends it. Kept while the quest
-- stays finished, because asking makes tables.
local function ReadReady(record)
	if not record.complete then
		record.ready, record.auto = nil, nil
	elseif not record.ready and record.logIndex then
		if record.auto == nil then
			local info = C_QuestLog.GetInfo(record.logIndex)
			if info then
				record.auto = info.isAutoComplete or false
			end
		end
		local text = record.auto and _G.QUEST_WATCH_CLICK_TO_COMPLETE or _G.GetQuestLogCompletionText(record.logIndex)
		if type(text) == "string" and not IsSecret(text) and text ~= "" then
			record.ready = text
		end
	end
end

local function ReadColor(record)
	local color
	if C_PlayerInfo.GetContentDifficultyQuestForPlayer and _G.GetDifficultyColor then
		color = _G.GetDifficultyColor(C_PlayerInfo.GetContentDifficultyQuestForPlayer(record.id))
	end
	record.color = color or _G.NORMAL_FONT_COLOR
end

-- Returns nil while the client has no title for the quest yet, for a moment after
-- login. The next quest log update brings it.
local function Read(questID, focused)
	local record = records[questID]
	local isNew = not record
	if isNew then
		record = { id = questID, lines = {} }
	end
	if not record.title then
		record.title = C_QuestLog.GetTitleForQuestID(questID)
		if not record.title or record.title == "" then
			record.title = nil
			return nil
		end
	end
	records[questID] = record

	-- Asked for until the client knows them, then kept.
	if not record.zone then
		record.zone = ReadZone(questID)
	end
	if not record.level or record.level <= 0 then
		record.level = C_QuestLog.GetQuestDifficultyLevel(questID)
		record.elite = C_QuestLog.IsEliteQuest(questID)
	end

	local wasComplete = record.complete
	record.complete = C_QuestLog.IsComplete(questID) and true or false
	record.failed = C_QuestLog.IsFailed(questID) and true or false
	record.finishedNow = not isNew and record.complete and not wasComplete
	record.focused = questID == focused
	record.ends = timers[questID]
	ReadColor(record)
	ReadObjectives(record, isNew)
	ReadItem(record)
	ReadReady(record)
	ReadKind(record)
	return record
end

-- "[12+] Title", the way the quest log writes it, with a star before the title of
-- a quest that is new in Forever.
function Module.QuestTitle(record, showLevel)
	local title = K.QuestStar(record.id) .. record.title
	if showLevel and record.level and record.level > 0 then
		return format("[%d%s] %s", record.level, record.elite and "+" or "", title)
	end
	return title
end

-- Returns the tracked quests and every record by quest ID. An untracked quest drops
-- its record.
function Module:CollectQuests()
	wipe(timers)
	wantsMoney = false
	local running = C_QuestLog.GetQuestTimers and C_QuestLog.GetQuestTimers()
	if running then
		local now = GetTime()
		for _, info in ipairs(running) do
			timers[info.questID] = now + info.questTimer
		end
	end

	local focused = C_SuperTrack.GetSuperTrackedQuestID()
	local knew = slainSeen
	wipe(list)
	for _, record in pairs(records) do
		record.tracked = false
	end
	for index = 1, C_QuestLog.GetNumQuestWatches() do
		local questID = C_QuestLog.GetQuestIDForQuestWatchIndex(index)
		local record = questID and Read(questID, focused)
		if record then
			record.tracked = true
			list[#list + 1] = record
		end
	end
	for questID, record in pairs(records) do
		if not record.tracked then
			records[questID] = nil
		end
	end
	-- The first kill line tells how to read the quests before it, so once more.
	if slainSeen and not knew then
		return self:CollectQuests()
	end
	return list, records
end

-- Sorting

local function ByTitle(a, b)
	if a.title ~= b.title then
		return a.title < b.title
	end
	return a.id < b.id
end

local function ByLevel(a, b)
	local levelA, levelB = a.level or 0, b.level or 0
	if levelA ~= levelB then
		return levelA < levelB
	end
	return ByTitle(a, b)
end

local function ByRank(a, b)
	if a.rank ~= b.rank then
		return a.rank < b.rank
	end
	return ByTitle(a, b)
end

-- Yards to where the quest goes on, or nil when the game does not know or it is on
-- another continent.
function Module.YardsTo(questID)
	local distance, onContinent = C_QuestLog.GetDistanceSqToQuest(questID)
	if not IsSecret(distance) and distance and onContinent then
		return floor(sqrt(distance) + 0.5)
	end
end

local function ReadDistances(quests)
	for index = 1, #quests do
		local record = quests[index]
		local distance, onContinent = C_QuestLog.GetDistanceSqToQuest(record.id)
		record.distance = (distance and onContinent) and distance or huge
	end
end

-- Finished quests go ahead of the chosen order when that is asked for.
local readyFirst, compare = false, ByLevel
local function InOrder(a, b)
	if readyFirst and a.complete ~= b.complete then
		return a.complete
	end
	return compare(a, b)
end

-- Never past a finished quest that leads the list.
local function Passes(record, above)
	return record.distance < above.distance * NEARER and not (readyFirst and record.complete ~= above.complete)
end

-- Starts from the order on screen. The margin makes this no true order, so
-- table.sort cannot do it.
local function ByDistance(quests)
	for _, record in ipairs(quests) do
		record.rank = record.rank or huge
	end
	compare = ByRank
	sort(quests, InOrder)
	for index = 2, #quests do
		local record = quests[index]
		local at = index
		while at > 1 and Passes(record, quests[at - 1]) do
			quests[at] = quests[at - 1]
			at = at - 1
		end
		quests[at] = record
	end
	for index, record in ipairs(quests) do
		record.rank = index
	end
end

local function Order(quests)
	local mode = C.QuestTracker.SortBy
	readyFirst = C.QuestTracker.ReadyFirst
	if mode == "DISTANCE" then
		ReadDistances(quests)
		ByDistance(quests)
	else
		compare = mode == "TITLE" and ByTitle or ByLevel
		sort(quests, InOrder)
	end
end

local function ZoneOrder(a, b)
	if a.current ~= b.current then
		return a.current
	end
	return a.zone < b.zone
end

local function NewGroup(zone)
	local group = groupPool[#groups + 1]
	if not group then
		group = { quests = {} }
		groupPool[#groups + 1] = group
	end
	wipe(group.quests)
	group.zone = zone
	group.current = false
	groups[#groups + 1] = group
	return group
end

-- The names the zone you are in goes by. The map and the game can differ.
local function CurrentZone()
	local mapID = C_Map.GetBestMapForUnit("player")
	local info = mapID and C_Map.GetMapInfo(mapID)
	return info and info.name, GetRealZoneText()
end

function Module.IsCurrentZone(zone)
	local mapName, zoneName = CurrentZone()
	return zone == mapName or zone == zoneName
end

-- An ordered list of groups, the zone you are in first. With zone groups off it is
-- one group without a name.
function Module:BuildGroups(quests)
	wipe(groups)
	wipe(groupOf)
	local byZone, zoneOnly = C.QuestTracker.GroupByZone, C.QuestTracker.ZoneOnly
	local mapName, zoneName = CurrentZone()
	for index = 1, #quests do
		local record = quests[index]
		local zone = record.zone or L["Other"]
		local current = zone == mapName or zone == zoneName
		if current or not zoneOnly then
			local key = byZone and zone or ALL
			local group = groupOf[key]
			if not group then
				group = NewGroup(byZone and zone or nil)
				group.current = byZone and current
				groupOf[key] = group
			end
			group.quests[#group.quests + 1] = record
		end
	end
	for index = 1, #groups do
		Order(groups[index].quests)
	end
	sort(groups, ZoneOrder)
	return groups
end

function Module:Groups()
	return groups
end

-- Whether the distances now give another order than the one drawn last.
function Module:OrderChanged()
	for index = 1, #groups do
		local quests = groups[index].quests
		ReadDistances(quests)
		for at = 2, #quests do
			if Passes(quests[at], quests[at - 1]) then
				return true
			end
		end
	end
	return false
end
