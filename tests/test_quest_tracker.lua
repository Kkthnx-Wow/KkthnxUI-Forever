-- The quest tracker: records and order, the drawn list, the held list in combat,
-- and that nothing secure and nothing of Blizzard's is touched the wrong way.
local env = sandbox.env
local place = "none" -- the kind of instance the player is in
env.IsInInstance = function()
	return place ~= "none", place
end

-- A quest log

local log = {} -- questID -> quest
local watched = {}
local questTimers = {}
local focused
local removed = {}

local function Quest(id, zone, level, title, objectives)
	local quest = { id = id, zone = zone, level = level, title = title, objectives = objectives or {} }
	log[id] = quest
	watched[#watched + 1] = id
	return quest
end

local headers = {}
env.C_QuestLog = {
	GetNumQuestWatches = function()
		return #watched
	end,
	GetQuestIDForQuestWatchIndex = function(index)
		return watched[index]
	end,
	GetTitleForQuestID = function(id)
		return log[id] and log[id].title
	end,
	GetHeaderIndexForQuest = function(id)
		headers[id + 100000] = log[id].zone
		return log[id].zone and id + 100000
	end,
	GetQuestTagInfo = function(id)
		return log[id].tag and { tagID = log[id].tag }
	end,
	GetInfo = function(index)
		if not headers[index] then
			return { frequency = log[index].often or 0, isAutoComplete = log[index].auto or false }
		end
		return { title = headers[index], isHeader = true }
	end,
	GetLogIndexForQuestID = function(id)
		return id
	end,
	GetQuestDifficultyLevel = function(id)
		return log[id].level
	end,
	IsEliteQuest = function(id)
		return log[id].elite or false
	end,
	IsComplete = function(id)
		return log[id].complete or false
	end,
	IsFailed = function(id)
		return log[id].failed or false
	end,
	GetQuestObjectives = function(id)
		local out = {}
		for i, o in ipairs(log[id].objectives) do
			out[i] = { text = o.text or (o[1] .. "/" .. o[2] .. " " .. o[3]), numFulfilled = o[1], numRequired = o[2], finished = o[1] >= o[2] and o[2] > 0, type = o.type or "monster" }
		end
		return out
	end,
	GetRequiredMoney = function(id)
		return log[id].money or 0
	end,
	GetQuestTimers = function()
		return questTimers
	end,
	GetDistanceSqToQuest = function(id)
		if log[id].distance then
			return log[id].distance, true
		end
	end,
	RemoveQuestWatch = function(id)
		removed[#removed + 1] = id
	end,
}
-- The log as the header menu walks it: a heading, then its quests.
local entries = {}
local added = {}
env.C_SuperTrack = {
	GetSuperTrackedQuestID = function()
		return focused
	end,
	SetSuperTrackedQuestID = function(id)
		focused = id ~= 0 and id or nil
	end,
}
env.C_PlayerInfo = {
	GetContentDifficultyQuestForPlayer = function()
		return 1
	end,
}
local yellow = { r = 1, g = 0.82, b = 0 }
env.GetDifficultyColor = function()
	return yellow
end
local here = "Westfall"
env.GetRealZoneText = function()
	return here
end
env.C_Map = {
	GetBestMapForUnit = function()
		return 52
	end,
	GetMapInfo = function()
		return { name = here }
	end,
}
env.GetQuestLogSpecialItemInfo = function(index)
	local quest = log[index]
	if quest and quest.item then
		return "|Hitem:" .. quest.item .. "::|h[Item]|h", 1, 1, quest.keepItem or false
	end
end
env.IsQuestLogSpecialItemInRange = function()
	return 0
end
env.C_Item = {
	GetItemCount = function()
		return 1
	end,
	GetItemCooldown = function()
		return 0, 0, true
	end,
	GetItemIconByID = function()
		return 134400
	end,
}
env.GetMoney = function()
	return 100
end
env.UnitExists = function()
	return false
end
env.FAILED = "Failed"
env.QUEST_MONSTERS_KILLED = "%s slain: %d/%d"
env.C_RestrictedActions = false -- K.MenuBlocked falls back on the combat check
env.Constants = { QuestWatchConsts = { MAX_QUEST_WATCHES = 25 } }
env.IsModifiedClick = function()
	return false
end
local opened = {}
env.QuestMapFrame_OpenToQuestDetails = function(id)
	opened[#opened + 1] = id
end
env.ChatFrameUtil = {
	TryInsertQuestLinkForQuestID = function()
		return false
	end,
}
env.Questie = false
env.InputUtil = {
	IsGamepadUIEnabled = function()
		return false
	end,
}

local tickers = {}
env.C_Timer.NewTicker = function(interval, fn)
	local ticker = { interval = interval, fn = fn, live = true }
	ticker.Cancel = function()
		ticker.live = false
	end
	tickers[#tickers + 1] = ticker
	return ticker
end
local function LiveTickers()
	local count = 0
	for _, ticker in ipairs(tickers) do
		count = count + (ticker.live and 1 or 0)
	end
	return count
end

-- Text that measures and wraps, attributes, and a mouse the test moves.
local under
local widgets = {
	GetStringWidth = function(self)
		return #tostring(rawget(self, "__text") or "") * 6
	end,
	GetStringHeight = function(self)
		local width = rawget(self, "__w")
		return 12 * math.max(1, width and math.ceil(self:GetStringWidth() / width) or 1)
	end,
	SetAttribute = function(self, key, value)
		rawset(self, "__" .. key, value)
	end,
	GetAttribute = function(self, key)
		return rawget(self, "__" .. key)
	end,
	IsTruncated = function()
		return false
	end,
	GetHeight = function(self)
		return rawget(self, "__h") or 0
	end,
	IsMouseOver = function(self)
		return under == self
	end,
}
sandbox.frameIndexNil = {}
sandbox.frameIndex = function(_, key)
	return widgets[key]
end

-- Every template'd secure button, and every frame, by what is done to it.
local secure = {}
sandbox.onCreateFrame = function(frame, _, _, parent, template)
	frame.madeWith = template
	if template and template:find("Secure") then
		secure[#secure + 1] = frame
		secure[parent] = true
	end
end

env.KkthnxUIDB = {} -- read at load by the debug streams, which stay off
env.UIParent:SetSize(1920, 1080)
local tip = { lines = {} }
env.GameTooltip = {
	IsOwned = function(_, owner)
		return tip.owner == owner
	end,
	SetOwner = function(_, owner)
		tip.owner, tip.lines = owner, {}
	end,
	ClearAllPoints = function() end,
	SetPoint = function() end,
	SetText = function(_, words)
		tip.lines[1] = words
	end,
	AddDoubleLine = function(_, words, value)
		tip.lines[#tip.lines + 1] = words .. ": " .. value
	end,
	AddLine = function(_, words)
		tip.lines[#tip.lines + 1] = words
	end,
	Show = function() end,
	Hide = function()
		tip.owner = nil
	end,
}
env.GetQuestLogQuestText = function(index)
	return "The long story.", log[index].summary
end
env.GetQuestLogCompletionText = function(index)
	return log[index].back
end
env.QUEST_WATCH_CLICK_TO_COMPLETE = "Click to complete"
env.UnitClass = function()
	return "Warlock", "WARLOCK", 9
end
env.GetProfessions = function()
	return nil, 4
end
env.GetProfessionInfo = function(index)
	return index == 4 and "Blacksmithing" or nil
end
env.Enum = env.Enum or {}
env.Enum.QuestTag = { Group = 1, PvP = 41, Raid = 62, Dungeon = 81, Heroic = 85, Raid10 = 88, Raid25 = 89 }
env.Enum.QuestFrequency = { Default = 0, Daily = 1, Weekly = 2 }
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
for _, file in ipairs({ "Core", "Data", "Display", "Items", "Click", "Menu" }) do
	sandbox:load("Modules/QuestTracker/" .. file .. ".lua")
end
local Module = sandbox:module("QuestTracker")
C.QuestTracker.Enable = true

-- Objective text

local function split(text, have, need, label, count)
	local gotLabel, gotCount = Module.SplitObjective(text, have, need)
	check(gotLabel == label and gotCount == count, "splits " .. text .. ", got " .. tostring(gotLabel) .. " and " .. tostring(gotCount))
end
split("3/8 Boar Meat", 3, 8, "Boar Meat", "3/8")
split("Boar Meat: 3/8", 3, 8, "Boar Meat", "3/8")
split("野猪肉：3/8", 3, 8, "野猪肉", "3/8")
split("Speak with Gryan", 0, 1, "Speak with Gryan", nil)
split("Speak with Gryan", 0, 0, "Speak with Gryan", nil)
split("0/2 |4Wolf:Wolves; slain", 0, 2, "0/2 |4Wolf:Wolves; slain", nil)
split("3/8", 3, 8, "3/8", nil)

-- Blizzard's tracker

-- Fails the test on anything but reading, SetAlpha and EnableMouse.
local function BlizzardFrame(children)
	local frame = { alpha = 1, mouse = true, id = nil }
	local allowed = {
		GetEffectiveScale = function()
			return 1
		end,
		GetAlpha = function()
			return frame.alpha
		end,
		SetAlpha = function(_, alpha)
			frame.alpha = alpha
		end,
		IsVisible = function()
			return not frame.gone
		end,
		GetRect = function()
			return unpack(frame.rect or {})
		end,
		IsForbidden = function()
			return false
		end,
		IsMouseEnabled = function()
			return frame.mouse
		end,
		EnableMouse = function(_, on)
			check(not sandbox.inCombat, "the mouse of a Blizzard frame is left alone in combat")
			frame.mouse = on
		end,
		GetChildren = function()
			return unpack(children or {})
		end,
		SetIgnoreParentAlpha = function(_, on)
			frame.ownAlpha = on
		end,
	}
	local proxy = setmetatable({}, {
		__index = function(_, key)
			if allowed[key] then
				return allowed[key]
			end
			if key == "Header" or key == "NineSlice" or key == "GetExistingBlock" or key == "HeaderButton" or key == "id" or key == "popUpType" then
				return frame[key]
			end
			error("reads or calls " .. tostring(key) .. " on a Blizzard frame", 2)
		end,
		__newindex = function(_, key)
			error("writes " .. tostring(key) .. " to a Blizzard frame", 2)
		end,
	})
	return proxy, frame
end

local titleButton, titleState = BlizzardFrame()
local block, blockState = BlizzardFrame({ titleButton })
blockState.HeaderButton = titleButton
local popup, popupState = BlizzardFrame()
popupState.popUpType, popupState.gone = "COMPLETE", true
local pooled, pooledState = BlizzardFrame() -- an item button of Blizzard's shared pool
local sectionChildren = { block, popup, pooled }
local section, sectionState = BlizzardFrame(sectionChildren)
sectionState.GetExistingBlock = function(_, id)
	if id == blockState.id then
		return block
	end
end
local campaign, campaignState = BlizzardFrame()
campaignState.GetExistingBlock = function() end
local tracker, trackerState = BlizzardFrame({ section })
local headerState, artState
trackerState.Header, headerState = BlizzardFrame()
trackerState.NineSlice, artState = BlizzardFrame()
env.ObjectiveTrackerFrame = tracker
env.QuestObjectiveTracker = section
env.CampaignQuestObjectiveTracker = campaign
local timerBox, timerState = BlizzardFrame()
env.QuestTimerFrame = timerBox
env.C_AddOns.IsAddOnLoaded = function()
	return true, true
end

-- Login, then quests

local early = Quest(1, "Westfall", 14, nil, { { 9, 15, "Red Bandana" } })
Module:OnEnable()
sandbox:runTimers()
check(#sandbox.errors == 0, "starts clean: " .. tostring(sandbox.errors[1]))
local frame = Module.frame
check(frame and not frame:IsShown(), "with no title known yet there is nothing to show")

check(sectionState.alpha == 0 and campaignState.alpha == 0, "the quest sections are made invisible")
check(trackerState.alpha == 1 and trackerState.mouse == true, "the tracker around them is left as it is")
check(headerState.alpha == 0 and headerState.mouse == false and artState.alpha == 0, "its header and background are not")
check(titleState.mouse == false, "the unseen title takes no mouse")
check(popupState.ownAlpha == true and popupState.mouse == true, "the click to complete box stays in sight and clickable")
check(pooledState.mouse == false and timerState.alpha == 0, "the item button and the timer box are quiet too")

early.title = "The Defias Brotherhood"
early.elite = true
Quest(2, "Duskwood", 25, "Worgen in the Woods", { { 0, 6, "Nightbane Shadow Weaver" } })
Quest(3, "Westfall", 15, "Poor Old Blanchy", { { 8, 8, "Handful of Oats" } })
log[3].complete = true
local function look()
	sandbox:fire("QUEST_LOG_UPDATE")
	sandbox:runTimers()
end
look()
check(frame:IsShown(), "quests bring the tracker up")

-- Order

local function order()
	local out = {}
	for _, group in ipairs(Module:BuildGroups((Module:CollectQuests()))) do
		for _, quest in ipairs(group.quests) do
			out[#out + 1] = quest.id
		end
	end
	return table.concat(out, " ")
end
check(order() == "1 3 2", "current zone first, then by level, got " .. order())
C.QuestTracker.SortBy = "TITLE"
check(order() == "3 1 2", "by title inside the zone, got " .. order())
here = "Duskwood"
C.QuestTracker.GroupByZone = false
check(order() == "3 1 2", "one list by title, whatever the zone, got " .. order())
here = "Westfall"
C.QuestTracker.SortBy = "DISTANCE"
log[1].distance, log[2].distance = 100, 400
check(order() == "1 2 3", "nearest first, and one without a distance last, got " .. order())
log[2].distance = 90
check(order() == "1 2 3", "a little nearer is not enough to pass, got " .. order())
check(not Module:OrderChanged(), "and asks for no redraw")
log[2].distance = 50
check(Module:OrderChanged(), "clearly nearer asks for a redraw")
check(order() == "2 1 3", "clearly nearer passes, got " .. order())
C.QuestTracker.SortBy = "LEVEL"
C.QuestTracker.GroupByZone = true
Module:ApplySettings()
check(LiveTickers() == 0, "no ticker runs while nothing needs one")

-- What is drawn

local function rowOf(id)
	local content
	for _, candidate in ipairs(sandbox.frames) do
		if candidate.record and candidate.record.id == id and rawget(candidate, "Title") then
			content = candidate
		end
	end
	return content
end
local function text(fontString)
	return rawget(fontString, "__text")
end
check(text(rowOf(1).Title) == "[14+] The Defias Brotherhood", "level, elite mark and title, got " .. tostring(text(rowOf(1).Title)))
check(text(rowOf(1).lines[1]) == "Red Bandana" and text(rowOf(1).lines[1].Count) == "9/15", "an objective and its count")
check(text(rowOf(3).lines[1]) == "Ready to turn in", "a finished quest has one line that says so")

local sets, plays = 0, 0
local line = rowOf(1).lines[1]
local setText = line.SetText
rawset(line, "SetText", function(...)
	sets = sets + 1
	return setText(...)
end)
rawset(rowOf(1).FlashFade, "Play", function()
	plays = plays + 1
end)
look()
check(sets == 0 and plays == 0, "a look without news sets no text and flashes nothing")
log[1].objectives[1][1] = 10
look()
check(text(line.Count) == "10/15" and plays == 1, "a new count is drawn and flashes once")
look()
check(plays == 1, "and does not flash again")

questTimers = { { questID = 1, questTimer = 65 } }
look()
check(text(rowOf(1).Corner) == "1:05" and LiveTickers() == 1, "a timed quest counts down, got " .. tostring(text(rowOf(1).Corner)))
sandbox.clock = sandbox.clock + 10
tickers[#tickers].fn()
check(text(rowOf(1).Corner) == "0:55", "each second, got " .. tostring(text(rowOf(1).Corner)))
questTimers = {}
look()
check(text(rowOf(1).Corner) == nil or text(rowOf(1).Corner) == "", "and stops")
check(LiveTickers() == 0, "with its ticker")

-- A timed quest that is not tracked has no row, so the game's box comes back.
questTimers = { { questID = 77, questTimer = 65 } }
look()
check(timerState.alpha == 1 and timerState.mouse == true, "the timer box shows for a timed quest that is not tracked")
questTimers = {}
look()
check(timerState.alpha == 0 and timerState.mouse == false, "and goes again")

-- Blizzard hands the pooled button to a bonus objective.
table.remove(sectionChildren)
look()
check(pooledState.mouse == true, "a button that left the quest section has its mouse back")

-- The client learns an item's name: a new text, no progress.
plays = 0
log[1].objectives[1][3] = "Red Silk Bandana"
look()
check(text(rowOf(1).lines[1]) == "Red Silk Bandana" and plays == 0, "a corrected name is drawn without a flash")

-- Coin.
log[1].money = 500
look()
check(rowOf(1).lines[2].shown and Module:WantsMoney(), "a quest that asks for coin says so")
log[1].money = nil
look()
check(not rowOf(1).lines[2].shown and not Module:WantsMoney(), "and stops when it is there")

-- A bag change without a quest item asks for nothing.
local refreshes = 0
local refresh = Module.Refresh
Module.Refresh = function(...)
	refreshes = refreshes + 1
	return refresh(...)
end
sandbox:fire("BAG_UPDATE_DELAYED")
sandbox:runTimers()
check(refreshes == 0, "a bag change alone draws nothing")

-- A count that falls is no progress.
plays = 0
log[1].objectives[1][1] = 3
look()
check(text(rowOf(1).lines[1].Count) == "3/15" and plays == 0, "a count that falls is drawn without a flash")
log[1].objectives[1][1] = 10
look()

-- Where to turn in.
check(text(rowOf(3).lines[1]) == "Ready to turn in", "with no word from the game a finished quest says it is ready")
log[3].back = "Return to Farmer Saldean"
look()
check(text(rowOf(3).lines[1]) == "Return to Farmer Saldean", "and else where to go")

-- Icons.
local function icon(id)
	return rowOf(id) and rowOf(id).icon
end
check(icon(3) == "quest-ready", "a finished quest has the question mark")
check(icon(1) == "quest-group", "an elite quest the group, got " .. tostring(icon(1)))
check(icon(2) == "quest-kill", "a quest to kill the sword, got " .. tostring(icon(2)))
local kinds = {
	{ "quest-dungeon", "Westfall", { tag = 81 } },
	{ "quest-raid", "Westfall", { tag = 88 } },
	{ "quest-pvp", "Westfall", { tag = 41 } },
	{ "quest-class", "Warlock", {} },
	{ "quest-profession", "Blacksmithing", {} },
	{ "quest-repeat", "Westfall", { often = 1 } },
	{ "quest-collect", "Westfall", { objectives = { { 1, 1, "Done", type = "monster" }, { 0, 1, "Open", type = "item" } } } },
	{ "quest-explore", "Westfall", { objectives = { { 0, 1, "Find it", type = "event" } } } },
	{ "quest-explore", "Westfall", { objectives = { { 0, 1, "Destroy the Demon Seed", type = "object" } } } },
	{ "quest-kill", "Westfall", { objectives = { { 0, 1, "Bazzalan slain" } } } },
	{ "quest-talk", "Westfall", { objectives = { { 0, 1, "Find Mankrik's Wife" } } } },
	{ "quest-kill", "Westfall", { objectives = { { 0, 5, "Prove your strength" } } } },
	{ "quest-normal", "Westfall", { objectives = { { 0, 1, "Odd", type = "brand new" } } } },
	{ "quest-delivery", "Westfall", { objectives = {} } },
	{ "quest-failed", "Westfall", { failed = true, tag = 81 } },
}
for index, kind in ipairs(kinds) do
	local quest = Quest(300 + index, kind[2], 10, "Kind " .. index, { { 0, 1, "Thing" } })
	for key, value in pairs(kind[3]) do
		quest[key] = value
	end
end
look()
for index, kind in ipairs(kinds) do
	check(icon(300 + index) == kind[1] and K.IconCoords[kind[1]] ~= nil, "shows " .. kind[1] .. ", got " .. tostring(icon(300 + index)))
end
local withIcon = rowOf(2).space
local function Indent(row)
	return (select(4, row.lines[1]:GetPoint(1))), (select(4, row.lines[1].Count:GetPoint(1)))
end
local inset, countEnd = Indent(rowOf(2))
check(inset == 12 and inset + countEnd == withIcon, "objectives stand 12 in from the title and counts end at the same edge")
C.QuestTracker.ShowIcons = false
Module:ApplySettings()
check(Indent(rowOf(2)) == 12, "without icons too")
check(rowOf(2).space > withIcon and not rowOf(2).Icon:IsShown(), "without icons the text has their room")
C.QuestTracker.ShowIcons = true
Module:ApplySettings()
check(rowOf(2).space == withIcon and rowOf(2).Icon:IsShown(), "and gives it back")
for _ = 1, #kinds do
	table.remove(watched)
end

-- The background.
local panel
for _, candidate in ipairs(sandbox.frames) do
	if rawget(candidate, "Fill") then
		panel = candidate
	end
end
check(panel and not panel:IsShown(), "there is no background until it is asked for")
C.QuestTracker.Background = true
Module:ApplySettings()
check(panel:IsShown(), "and there is one then, without a reload")
C.QuestTracker.Background = false
Module:ApplySettings()
check(not panel:IsShown(), "and it goes again")

-- A quest the player ends with a click.
Quest(320, "Westfall", 10, "By click", {}).auto = true
log[320].complete, log[320].back = true, "Return to nobody"
look()
check(text(rowOf(320).lines[1]) == "Click to complete", "a quest that ends with a click says so")
table.remove(watched)

-- The current zone only.
C.QuestTracker.ZoneOnly = true
Module:ApplySettings()
check(rowOf(2) == nil and rowOf(1) ~= nil, "Current Zone Only leaves the other zone out")
here = "Duskwood"
sandbox:fire("ZONE_CHANGED_NEW_AREA")
sandbox:runTimers()
check(rowOf(2) ~= nil and rowOf(1) == nil, "and follows you")
here = "Tanaris"
look()
check(rowOf(1) == nil and rowOf(2) == nil and frame:IsShown(), "where no quest is, the header stays with the count")
here = "Westfall"
C.QuestTracker.ZoneOnly = false
Module:ApplySettings()
plays = 0
look()
check(rowOf(1) ~= nil and rowOf(2) ~= nil and plays == 0, "switched off, all are back without a flash")

-- Folding a zone.
local westfall
for _, candidate in ipairs(sandbox.frames) do
	if rawget(candidate, "zone") == "Westfall" and candidate.Chevron then
		westfall = candidate
	end
end
westfall.__scripts.OnClick(westfall)
check(rowOf(1) == nil and rowOf(2) ~= nil, "a folded zone puts its quests away, the others stay")
check(text(westfall.Count):find(" 1/2", 1, true) ~= nil, "and says how many of its quests are ready")
-- A timed quest in a folded zone has no row.
questTimers = { { questID = 1, questTimer = 65 } }
look()
check(timerState.alpha == 1, "a timed quest in a folded zone brings the timer box back")
questTimers = {}
look()
westfall.__scripts.OnClick(westfall)
check(rowOf(1) ~= nil, "a second click opens it")

-- Clicks

local cover = env.KKUI_QuestTrackerClick
blockState.id = 1
Module.OnRowEnter(rowOf(1))
check(cover:IsShown() and cover:GetAttribute("type") == "click", "a click button lies over the row under the mouse")
check(cover:GetAttribute("clickbutton") == titleButton, "and clicks Blizzard's own title")
check(tip.owner == rowOf(1) and tip.lines[1] == "The Defias Brotherhood", "and a tooltip names the quest")
cover.__scripts.OnLeave(cover)
check(tip.owner == nil, "which goes with the mouse")
log[1].summary = "Bring the bandanas."
Module.OnRowEnter(rowOf(1))
check(tip.lines[2] == "Bring the bandanas." and tip.lines[3] == "Distance: 10 yds" and #tip.lines == 5, "what it asks for, how far it is, then what a click does")
cover.__scripts.OnLeave(cover)
check(not cover:IsShown(), "it goes with the mouse")
Module.OnRowEnter(rowOf(2))
check(not cover:IsShown(), "without a Blizzard title there is no click button")
Module.OnRowClick(rowOf(2), "LeftButton")
check(opened[1] == 2, "our own click opens the quest then")
Module.OnRowLeave(rowOf(2))

-- Items and combat

local roomy = C.QuestTracker.Width - 6 - (C.QuestTracker.FontSize + 2) - 6 -- the edge, the icon and its gap
log[1].item = 2856
sandbox:fire("BAG_UPDATE_DELAYED")
sandbox:runTimers()
check(refreshes > 0, "a quest item in the bags does")
local itemButton
for _, candidate in ipairs(secure) do
	if candidate:GetAttribute("type") == "item" then
		itemButton = candidate
	end
end
check(itemButton and itemButton:IsShown() and itemButton:GetAttribute("item") == "item:2856", "the quest's item has a button")
check(Module:ItemCount() == 1, "one of them")
check(itemButton.x < 0 and rowOf(1).space == roomy, "it stands left of the list and takes no room from the text")
widgets.GetLeft = function()
	return 0
end
Module.mover.OnMoved()
sandbox:runTimers()
check(itemButton.x > 0 and rowOf(1).space < roomy, "at the edge of the screen it moves inside")
widgets.GetLeft = nil
look()
check(itemButton.x == -34, "and out again")
C.QuestTracker.Background = true
Module:ApplySettings()
check(itemButton.x == -46, "it stands outside the background, got " .. tostring(itemButton.x))
C.QuestTracker.Background = false
Module:ApplySettings()
check(itemButton.x == -34, "and comes back")
local grey, red = K.Colors.muted, K.Colors.negative
log[2].objectives[1][1] = 0
look()
check(rowOf(2).lines[1].Count.color == grey, "a count not begun is grey")
log[2].objectives[1][1], log[2].objectives[1][2] = 1, 60
look()
check(rowOf(2).lines[1].Count.color ~= grey and rowOf(2).lines[1].Count.color ~= red, "the first of many is not")

-- From here on any protected call on a secure frame fails the test.
local guarded = { env.KKUI_QuestTrackerItems, Module.mover }
for _, candidate in ipairs(secure) do
	guarded[#guarded + 1] = candidate
end
local PROTECTED = { "Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetSize", "SetWidth", "SetHeight", "SetAttribute", "SetParent", "EnableMouse", "SetScale", "SetFrameLevel", "SetFrameStrata" }
for _, candidate in ipairs(guarded) do
	for _, method in ipairs(PROTECTED) do
		local original = candidate[method]
		rawset(candidate, method, function(...)
			check(not sandbox.inCombat, method .. " on a secure frame in combat")
			return original(...)
		end)
	end
end

Module.OnRowEnter(rowOf(1))
sandbox:fire("PLAYER_REGEN_DISABLED")
check(not cover:IsShown(), "the click button is gone before the fight starts")
sandbox.inCombat = true
Module.OnRowEnter(rowOf(1))
Module.OnRowLeave(rowOf(1))

local y, height = rowOf(1).y, rowOf(1).placedHeight
local y2 = rowOf(2).y
log[1].objectives[1][1] = 15
log[1].complete = true
Quest(4, "Westfall", 5, "New in the fight", { { 0, 1, "Thing" } })
table.remove(watched, 2) -- quest 2 is turned in
look()
check(text(rowOf(1).lines[1]) == "Ready to turn in", "texts keep up in the fight")
check(rowOf(1).y == y and rowOf(1).placedHeight == height, "the row keeps its place and height")
check(rowOf(4) == nil, "a new quest waits")
check(rowOf(2) and rowOf(2).y == y2 and rowOf(2):GetAlpha() < 1, "a quest that is gone is dimmed where it stood")
log[2].summary = "Another quest's text."
local whereIs = env.C_QuestLog.GetLogIndexForQuestID
env.C_QuestLog.GetLogIndexForQuestID = function(id)
	return id ~= 2 and id or nil
end
Module.OnRowEnter(rowOf(2))
check(tip.lines[1] == "Worgen in the Woods" and #tip.lines == 3, "a quest that is gone shows no other quest's text")
Module.OnRowLeave(rowOf(2))
env.C_QuestLog.GetLogIndexForQuestID = whereIs
westfall.__scripts.OnClick(westfall)
check(rowOf(1) ~= nil, "folding waits")
local space = rowOf(1).space
C.QuestTracker.Width = 300
Module:ApplySettings()
look()
check(rowOf(1).space == space, "a width changed in the fight does not reach held rows")
sandbox:fire("BAG_UPDATE_COOLDOWN")
sandbox:fire("PLAYER_TARGET_CHANGED")
opened = {}
Module.OnRowClick(rowOf(1), "LeftButton")
check(#opened == 0, "a click in combat opens nothing")
check(#sandbox.errors == 0, "no errors in combat: " .. tostring(sandbox.errors[1]))

watched[#watched + 1] = 2
look()
check(rowOf(2):GetAlpha() == 1, "a quest tracked again in the fight is whole again")
table.remove(watched)
-- An objective list that grows does not fit the held row.
log[1].complete = false
log[1].objectives = { { 1, 2, "One" }, { 1, 2, "Two" }, { 1, 2, "Three" }, { 1, 2, "Four" } }
look()
check(not rowOf(1).lines[4].shown, "lines past the held height wait")
local flashes = 0
rawset(rowOf(1).FlashFade, "Play", function()
	flashes = flashes + 1
end)
log[1].objectives[4][1] = 2
look()
check(flashes == 0, "and a line that waits does not flash over the next quest")
log[1].complete = true

under = rowOf(1)
Module.OnRowEnter(under)
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(cover:IsShown(), "after the fight the row under the mouse has its click button back")
under = nil
Module:DropHover()
check(rowOf(4) ~= nil and rowOf(2) == nil, "the end of the fight brings the list up to date")
check(rowOf(4).y < rowOf(1).y, "in the right order")
check(not itemButton:IsShown() and Module:ItemCount() == 0, "the item of a finished quest is gone")
check(rowOf(1).placedWidth == 300, "a setting changed in the fight is applied after it")

-- In combat without item buttons nothing is held.
sandbox.inCombat = true
Quest(5, "Westfall", 6, "Free to move", { { 0, 1, "Thing" } })
log[5].item = 99
look()
check(rowOf(5) ~= nil, "without item buttons a new quest shows in combat")
sandbox.inCombat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
sandbox:runTimers()
check(Module:ItemCount() == 1, "its item button follows after the fight")

-- A long list rests on whole quests.
watched = {}
for id = 200, 224 do
	Quest(id, id < 210 and "Westfall" or "Duskwood", 10, "Quest " .. id, { { 0, 1, "Thing" }, { 0, 2, "Other thing" } })
end
look()
local scroll
for _, candidate in ipairs(sandbox.frames) do
	if candidate.__scripts.OnMouseWheel then
		scroll = candidate
	end
end
local offsets = {}
rawset(scroll, "SetVerticalScroll", function(_, value)
	offsets[#offsets + 1] = value
end)
local function whole()
	local at, bottom = offsets[#offsets] or 0, (offsets[#offsets] or 0) + scroll:GetHeight()
	for _, id in ipairs(watched) do
		local row = rowOf(id)
		local top, low = row.y, row.y + row.placedHeight
		if (top < at and low > at) or (top < bottom and low > bottom) then
			return false
		end
	end
	return true
end
check(whole(), "the list ends under a whole quest")
local allWhole = true
for _ = 1, 40 do
	scroll.__scripts.OnMouseWheel(scroll, -1)
	allWhole = allWhole and whole()
end
check(allWhole, "and still does at every step of the wheel")
local last = rowOf(224).record and rowOf(224) or nil
check(offsets[#offsets] > 0 and last and last.y + last.placedHeight <= offsets[#offsets] + scroll:GetHeight(), "the wheel reaches the last quest")
for _ = 1, 40 do
	scroll.__scripts.OnMouseWheel(scroll, 1)
end
check(offsets[#offsets] == 0, "and comes back to the top")

-- The background ends 12 below what the list shows, at every place it rests.
local function Hugs()
	local _, _, _, _, up = panel:GetPoint(panel:GetNumPoints())
	local _, _, _, _, down = scroll:GetPoint(1)
	return frame:GetHeight() - up == scroll:GetHeight() - down + 12
end
for _ = 1, 40 do
	scroll.__scripts.OnMouseWheel(scroll, -1)
	check(Hugs(), "the background follows the list down")
end
for _ = 1, 40 do
	scroll.__scripts.OnMouseWheel(scroll, 1)
end
check(Hugs(), "and back up")

-- A quest taller than the list can be read to its end.
local many = {}
for index = 1, 60 do
	many[index] = { 0, 1, "Step " .. index }
end
watched = {}
Quest(400, "Westfall", 10, "Endless", many)
look()
local tall = rowOf(400)
check(tall.placedHeight > scroll:GetHeight(), "one quest is taller than the list")
local seen, past = 0, 0
for _ = 1, 40 do
	scroll.__scripts.OnMouseWheel(scroll, -1)
	past = math.max(past, offsets[#offsets] - seen)
	seen = offsets[#offsets]
end
check(seen + scroll:GetHeight() >= tall.y + tall.placedHeight and past <= scroll:GetHeight(), "the wheel reaches its end and skips nothing")

-- One that fits alone, but not together with its heading.
local steps = {}
repeat
	steps[#steps + 1] = { 0, 1, "Step" }
	log[400].objectives = steps
	look()
until tall.y + tall.placedHeight > scroll:GetHeight()
for _ = 1, 5 do
	scroll.__scripts.OnMouseWheel(scroll, -1)
end
check(offsets[#offsets] + scroll:GetHeight() >= tall.y + tall.placedHeight, "a heading does not push the end of its quest out of reach")

-- What stays of Blizzard's tracker pushes the list down.
widgets.GetLeft = function()
	return 1500
end
widgets.GetRight = function()
	return 1760
end
widgets.GetTop = function()
	return 800
end
widgets.GetEffectiveScale = function()
	return 1
end
watched = { 2 }
look()
local before = Module.frame:GetHeight()
env.ScenarioObjectiveTracker = {
	IsVisible = function()
		return true
	end,
	GetRect = function()
		return 1500, 700, 250, 90
	end,
	GetEffectiveScale = function()
		return 1
	end,
}
look()
check(Module.frame:GetHeight() == before + 106, "a scenario has the room above the list, got " .. (Module.frame:GetHeight() - before))
env.UIWidgetObjectiveTracker = {
	IsVisible = function()
		return true
	end,
	GetRect = function()
		return 1500, 600, 250, 90
	end,
	GetEffectiveScale = function()
		return 1
	end,
}
check(LiveTickers() == 1, "a scenario in sight is watched, since it slides without an event")
tickers[#tickers].fn()
check(Module.frame:GetHeight() == before + 206, "widgets under the scenario count too, got " .. (Module.frame:GetHeight() - before))
local tallest = C.QuestTracker.MaxHeight
C.QuestTracker.MaxHeight = 150
Module:ApplySettings()
check(scroll:GetHeight() > 20 and rowOf(2) ~= nil, "a tall scenario never takes all the room of the quests, got " .. scroll:GetHeight())
C.QuestTracker.MaxHeight = tallest
Module:ApplySettings()
env.ScenarioObjectiveTracker, env.UIWidgetObjectiveTracker = nil, nil

-- A tracked recipe starts where Blizzard's unseen quests end.
do
	local recipeTop = 800 - 170
	local many = { 1, 2, 3, 4, 5, 6 }
	watched = many
	look()
	local free = Module.frame:GetHeight()
	env.ProfessionsRecipeTracker = {
		IsVisible = function()
			return true
		end,
		GetRect = function()
			return 1500, recipeTop - 60, 250, 60
		end,
		GetEffectiveScale = function()
			return 1
		end,
	}
	look()
	check(free > 170 and Module.frame:GetHeight() <= 164, "a longer list ends 6 above a tracked recipe, got " .. free .. " and " .. Module.frame:GetHeight())
	recipeTop = 800 - 188
	check(Module:RoomChanged(), "a recipe that moves is noticed")
	look()
	check(Module.frame:GetHeight() <= 182 and Module.frame:GetHeight() > 164, "and the list follows it, got " .. Module.frame:GetHeight())
	recipeTop = 900
	look()
	check(Module.frame:GetHeight() == free, "one above the list takes nothing from it")
	env.ProfessionsRecipeTracker = nil
	watched = { 2 }
	look()
end

focused = 2
look()
check(rowOf(2).Mark:IsShown(), "the quest the game points to has its mark")
focused = nil
look()
check(not rowOf(2).Mark:IsShown(), "and loses it with the arrow")

-- A "click to complete" box is first in Blizzard's quest section.
look()
check(Module.frame:GetHeight() == before and LiveTickers() == 0, "with all of it gone the list is back at the top")
sectionState.rect = { 1500, 300, 250, 470 }
popupState.rect = { 1500, 660, 236, 68 }
popupState.gone = false
sandbox:fire("QUEST_AUTOCOMPLETE")
sandbox:runTimers()
check(Module.frame:GetHeight() == before + 146, "a box to click has the room above the list, got " .. (Module.frame:GetHeight() - before))
check(LiveTickers() == 1, "it is watched, since a click on it sends no event")
sectionState.rect = { 1500, 100, 250, 400 }
popupState.rect = { 1500, 390, 236, 68 }
look()
check(Module.frame:GetHeight() == before, "a section far below the top takes no room")
popupState.gone = true
look()
check(LiveTickers() == 0, "and nothing is watched once it is gone")
look()
check(LiveTickers() == 0, "and no longer when it is gone")
check(Module.frame:GetHeight() == before, "and gives it back")
widgets.GetLeft, widgets.GetRight, widgets.GetTop, widgets.GetEffectiveScale = nil, nil, nil, nil

-- What the first kill line teaches reaches the quests read before it.
sandbox:load("Modules/QuestTracker/Data.lua")
Quest(340, "Westfall", 10, "Lost in Battle", { { 0, 1, "Find Mankrik's Wife" } })
Quest(341, "Westfall", 10, "Kill", { { 0, 1, "Bazzalan slain" } })
watched = { 340, 341 }
look()
check(icon(340) == "quest-talk" and icon(341) == "quest-kill", "the order of the quests does not change their icons, got " .. tostring(icon(340)))

-- Sorting, folding and menu

do
	focused, here = nil, "Westfall"
	Quest(501, "Westfall", 10, "Alpha", { { 0, 2, "Thing" } }).distance = 100 * 100
	Quest(502, "Westfall", 12, "Beta", { { 0, 2, "Thing" } }).distance = 80 * 80
	Quest(503, "Westfall", 14, "Gamma", { { 0, 2, "Thing" } }).distance = 70 * 70
	Quest(504, "Duskwood", 20, "Delta", { { 0, 2, "Thing" } })
	watched = { 501, 502, 503, 504 }
	log[502].complete = true

	-- Ready first.
	check(order() == "501 502 503 504", "a finished quest keeps its place by default, got " .. order())
	C.QuestTracker.ReadyFirst = true
	check(order() == "502 501 503 504", "and leads its zone when asked to, got " .. order())
	C.QuestTracker.SortBy = "DISTANCE"
	local first = order()
	check(first:sub(1, 3) == "502", "by distance too, got " .. first)
	check(order() == first and not Module:OrderChanged(), "and the order rests while nobody moves")
	log[501].distance, log[503].distance = 10 * 10, 900 * 900
	check(Module:OrderChanged() and order() == "502 501 503 504", "the others still go by distance, got " .. order())
	log[502].distance = 1
	order()
	check(not Module:OrderChanged(), "a finished quest near the next one asks for no redraw")
	C.QuestTracker.ReadyFirst, C.QuestTracker.SortBy = false, "LEVEL"

	-- Distance.
	Module:ApplySettings()
	check((text(rowOf(501).Corner) or "") == "" and LiveTickers() == 0, "no distance and no ticker by default")
	local wide = rowOf(501).Title:GetWidth()
	C.QuestTracker.ShowDistance = true
	Module:ApplySettings()
	check(text(rowOf(501).Corner) == "10 yds", "the distance stands beside the title, got " .. tostring(text(rowOf(501).Corner)))
	check(rowOf(501).Title:GetWidth() < wide, "which leaves it room")
	check((text(rowOf(504).Corner) or "") == "" and rowOf(504).Title:GetWidth() == wide, "a quest without one keeps its whole line")
	check(LiveTickers() == 1 and tickers[#tickers].interval == 2, "one ticker follows you")
	local room = rowOf(501).Title:GetWidth()
	refreshes = 0
	log[501].distance = 250 * 250
	tickers[#tickers].fn()
	check(text(rowOf(501).Corner) == "250 yds" and refreshes == 0, "a new distance is only written")
	log[501].distance = 1500 * 1500
	tickers[#tickers].fn()
	check(refreshes == 1 and rowOf(501).Title:GetWidth() < room, "one with more digits gets more room")
	questTimers = { { questID = 501, questTimer = 65 } }
	look()
	check(text(rowOf(501).Corner) == "1:05", "a countdown goes before the distance")
	questTimers = {}
	C.QuestTracker.ShowDistance = false
	Module:ApplySettings()
	check(LiveTickers() == 0, "and the ticker stops with the option")

	-- Folding by itself.
	local function folded(id)
		return rowOf(id) == nil
	end
	C.QuestTracker.FoldOthers = true
	Module:ApplySettings()
	check(folded(504) and not folded(501), "turned on, it folds every other zone at once")
	Module:FoldZones(false)
	check(not folded(504), "all zones open again")
	look()
	check(not folded(504), "and stay open while you stay")
	log[501].item = 2856
	look()
	sandbox.inCombat = true
	here = "Duskwood"
	sandbox:fire("ZONE_CHANGED_NEW_AREA")
	sandbox:runTimers()
	check(not folded(501), "in a fight with an item button nothing folds")
	sandbox.inCombat = false
	sandbox:fire("PLAYER_REGEN_ENABLED")
	sandbox:runTimers()
	check(folded(501) and not folded(504), "after it the new zone is open and the rest folded")
	-- A distance that needs more room waits as well.
	C.QuestTracker.ShowDistance = true
	log[504].item = 2856
	log[504].distance = 45 * 45
	Module:ApplySettings()
	sandbox.inCombat = true
	local held = rowOf(504).Title:GetWidth()
	log[504].distance = 1200 * 1200
	tickers[#tickers].fn()
	check((text(rowOf(504).Corner) or "") == "", "in a held list a longer distance is not drawn over the title")
	look()
	check(rowOf(504).Title:GetWidth() == held, "nor does it make the title narrower")
	log[504].distance = 60 * 60
	tickers[#tickers].fn()
	check(text(rowOf(504).Corner) == "60 yds", "one that fits is written")
	log[504].distance = 1200 * 1200
	sandbox.inCombat = false
	sandbox:fire("PLAYER_REGEN_ENABLED")
	sandbox:runTimers()
	check(text(rowOf(504).Corner) == "1200 yds" and rowOf(504).Title:GetWidth() < held, "after the fight it is drawn with its room")
	C.QuestTracker.ShowDistance = false
	log[504].item, log[504].distance = nil, nil
	Module:ApplySettings()
	log[501].item = nil
	here = ""
	look()
	check(folded(501) and not folded(504), "a zone without a name, as on a loading screen, changes nothing")
	-- Westfall is folded, and entered with none of its quests tracked.
	watched = { 504 }
	here = "Westfall"
	look()
	watched = { 501, 502, 503, 504 }
	look()
	check(not folded(501) and folded(504), "a quest taken in the zone you are in is never folded away")
	C.QuestTracker.FoldOthers = false
	Module:ApplySettings()
	Module:FoldZones(true)
	check(folded(501) and folded(504), "all zones fold at once")
	Module:FoldZones(false)

	-- The tooltip.
	env.GetQuestLogRewardXP = function(id)
		return id == 501 and 1250 or 0
	end
	env.GetQuestLogRewardMoney = function(id)
		return id == 501 and 500 or 0
	end
	env.BreakUpLargeNumbers = function(n)
		return tostring(n)
	end
	env.PARTY_QUEST_STATUS_ON = "Party members on this quest:"
	local mates = 0
	env.QuestUtils_GetNumPartyMembersOnQuest = function()
		return mates
	end
	env.C_TooltipInfo = {
		GetQuestPartyProgress = function()
			return { lines = { { leftText = "Anna", leftColor = { r = 1, g = 1, b = 1 } }, { leftText = " - 1/2 Thing" } } }
		end,
	}
	local function tooltip(id)
		Module.OnRowEnter(rowOf(id))
		local out = table.concat(tip.lines, "|")
		Module:DropHover()
		return out
	end
	local words = tooltip(501)
	check(words:find("Experience: 1250", 1, true) and words:find("Money: ", 1, true), "the tooltip tells what the quest gives, got " .. words)
	check(words:find("Distance: 1500 yds", 1, true), "and how far it is, got " .. words)
	check(not words:find("Party", 1, true), "alone it says nothing about a group")
	mates = 1
	words = tooltip(501)
	check(words:find("Party members on this quest:|Anna| - 1/2 Thing", 1, true), "in one it tells how far the others are, got " .. words)
	words = tooltip(504)
	check(not words:find("Experience", 1, true) and not words:find("Money", 1, true) and not words:find("Distance", 1, true), "what is not known is left out, got " .. words)
	mates = 0

	-- A click on the icon.
	blockState.id = 501
	opened = {}
	Module.OnRowEnter(rowOf(501))
	local function press(button)
		cover.__scripts.PreClick(cover, button)
		local target = cover:GetAttribute("clickbutton")
		cover.__scripts.PostClick(cover, button)
		return target
	end
	check(press("LeftButton") == titleButton and focused == nil, "a click beside the icon goes to Blizzard's title")
	under = rowOf(501).Icon
	check(press("LeftButton") == nil and focused == 501, "one on the icon points the arrow at the quest instead")
	check(cover:GetAttribute("clickbutton") == titleButton, "and the next click is as before")
	check(press("RightButton") == titleButton and focused == 501, "a right click on the icon opens the menu as anywhere")
	press("LeftButton")
	check(focused == nil, "a second click clears it")
	Module.OnRowClick(rowOf(501), "LeftButton")
	check(focused == 501 and #opened == 0, "it works without a Blizzard title too")
	sandbox.inCombat = true
	Module.OnRowClick(rowOf(501), "LeftButton")
	check(focused == 501, "and is refused in combat")
	sandbox.inCombat = false
	C.QuestTracker.ShowIcons = false
	Module:ApplySettings()
	Module.OnRowClick(rowOf(501), "LeftButton")
	check(focused == 501 and opened[1] == 501, "without icons the click opens the quest")
	C.QuestTracker.ShowIcons = true
	Module:ApplySettings()
	under, focused = nil, nil
	Module:DropHover()

	-- The header's menu.
	local items
	local function Description()
		local root = {}
		local function Add(kind)
			return function(_, label, a, b, data)
				local item = Description()
				item.kind, item.label, item.a, item.b, item.data, item.on = kind, label, a, b, data, true
				item.SetEnabled = function(_, on)
					item.on = on
				end
				items[label] = item
				return item
			end
		end
		root.CreateTitle, root.CreateDivider = function() end, function() end
		root.CreateButton, root.CreateRadio, root.CreateCheckbox = Add("button"), Add("radio"), Add("check")
		return root
	end
	env.MenuUtil = {
		CreateContextMenu = function(_, build)
			items = {}
			build(nil, Description())
		end,
	}
	local header
	for _, candidate in ipairs(sandbox.frames) do
		if rawget(candidate, "hint") then
			header = candidate
		end
	end
	local function menu()
		items = nil
		header.__scripts.OnClick(header, "RightButton")
	end
	entries = {
		{ title = "Westfall", isHeader = true },
		{ questID = 501 },
		{ questID = 505 },
		{ questID = 506 },
		{ questID = 507, isHidden = true },
		{ title = "Duskwood", isHeader = true },
		{ questID = 508 },
	}
	env.C_QuestLog.GetNumQuestLogEntries = function()
		return #entries
	end
	local getInfo = env.C_QuestLog.GetInfo
	env.C_QuestLog.GetInfo = function(index)
		return entries[index] or getInfo(index)
	end
	env.C_QuestLog.GetQuestWatchType = function(id)
		for _, other in ipairs(watched) do
			if other == id then
				return 1
			end
		end
	end
	env.C_QuestLog.AddQuestWatch = function(id)
		added[#added + 1] = id
		return true
	end

	menu()
	check(items and items["Distance"].kind == "radio" and items["Quest Level"].a("LEVEL"), "a right click on the header opens its menu")
	items["Distance"].b("DISTANCE")
	check(C.QuestTracker.SortBy == "DISTANCE" and K.ActiveProfile.QuestTracker.SortBy == "DISTANCE", "the order picked there is kept")
	items["Quest Level"].b("LEVEL")
	items["Ready Quests First"].b()
	check(C.QuestTracker.ReadyFirst == true and items["Ready Quests First"].a(), "a switch there turns on")
	items["Ready Quests First"].b()
	check(C.QuestTracker.ReadyFirst == false, "and off")
	items["Track This Zone's Quests"].a()
	check(table.concat(added, " ") == "505 506", "it tracks what is not tracked in this zone, got " .. table.concat(added, " "))
	removed = {}
	items["Stop Tracking Finished Quests"].a()
	check(table.concat(removed, " ") == "502", "it stops tracking finished quests only, got " .. table.concat(removed, " "))
	removed = {}

	-- The game's limit.
	local complaints = 0
	env.OBJECTIVES_WATCH_TOO_MANY = "Too many"
	env.UIErrorsFrame = {
		AddMessage = function()
			complaints = complaints + 1
		end,
	}
	env.Constants.QuestWatchConsts.MAX_QUEST_WATCHES = 5
	env.C_QuestLog.AddQuestWatch = function(id)
		watched[#watched + 1] = id
		return true
	end
	menu()
	items["Track This Zone's Quests"].a()
	check(#watched == 5 and complaints == 1, "at the limit it stops and says so once")
	env.Constants.QuestWatchConsts.MAX_QUEST_WATCHES = 25
	watched = { 501 }
	log[501].complete = false
	entries = { { title = "Westfall", isHeader = true }, { questID = 501 } }
	look()
	menu()
	check(not items["Track This Zone's Quests"].on and not items["Stop Tracking Finished Quests"].on, "what would do nothing is greyed out")
	items["Fold All Zones"].a()
	check(folded(501), "it folds every zone")
	header.__scripts.OnClick(header, "LeftButton")
	items["Unfold All Zones"].a()
	check(not folded(501), "and opens them, the list itself too")

	-- In an instance, by the two options.
	local function enter(kind)
		place = kind
		look()
	end
	local store = env.KkthnxUIDB.questTracker[K.GetCharKey()]
	C.QuestTracker.InDungeons, C.QuestTracker.InBattlegrounds = "FOLD", "HIDE"
	enter("party")
	check(folded(501) and frame:IsShown() and not store.all, "a dungeon folds the list, and that is not saved")
	header.__scripts.OnClick(header, "LeftButton")
	look()
	check(not folded(501) and not store.all, "a click on the header opens it for this visit")
	header.__scripts.OnClick(header, "LeftButton")
	check(folded(501) and not store.all, "and folds it again")
	header.__scripts.OnClick(header, "LeftButton")
	enter("none")
	check(not folded(501), "outside it is open")
	enter("raid")
	check(folded(501), "the next visit folds it anew")
	enter("pvp")
	check(not frame:IsShown() and Module:ItemCount() == 0, "a battleground hides it, buttons too")
	check(not Module:HasLooseTimer(), "and leaves the game's timer box hidden")
	C.QuestTracker.InBattlegrounds = "SHOW"
	Module:ApplySettings()
	check(frame:IsShown() and not folded(501), "changing the option there brings it back")
	enter("none")
	header.__scripts.OnClick(header, "LeftButton")
	check(store.all == true and folded(501), "a fold made outside is saved as before")
	header.__scripts.OnClick(header, "LeftButton")
	C.QuestTracker.InDungeons = "SHOW"
	sandbox.inCombat = true
	menu()
	check(items == nil, "in combat it stays shut")
	sandbox.inCombat = false
	env.UIErrorsFrame = nil
	env.C_QuestLog.GetInfo = getInfo
	added = {}
end

-- The gold star of quests original Classic did not have.
do
	Quest(96877, "Westfall", 12, "Halikor's Hoof")
	C.QoL.ForeverStar = true
	look()
	local star = K.QuestStar(96877)
	local row = rowOf(96877)
	check(star ~= "" and text(row.Title) == "[12] " .. star .. "Halikor's Hoof", "a new quest has the star before its title, got " .. tostring(text(row.Title)))
	check(not text(rowOf(501).Title):find("|T", 1, true), "an old one does not")
	Module:HoverRow(row)
	check(tip.lines[1] == star .. "Halikor's Hoof", "its tooltip has it too, got " .. tostring(tip.lines[1]))
	check(tip.lines[2] == "New in WoW: Forever, not in original Classic.", "and says what it means, got " .. tostring(tip.lines[2]))
	Module:DropHover()
	C.QuestTracker.ShowLevel = false
	Module:ApplySettings()
	check(text(row.Title) == star .. "Halikor's Hoof", "without levels the star comes first")
	C.QuestTracker.ShowLevel = true
	C.QoL.ForeverStar = false
	Module:ApplySettings()
	check(text(row.Title) == "[12] Halikor's Hoof", "switched off it goes at once")
	Module:HoverRow(row)
	check(tip.lines[1] == "Halikor's Hoof" and tip.lines[2] ~= "New in WoW: Forever, not in original Classic.", "from the tooltip too")
	Module:DropHover()
	C.QoL.ForeverStar = true
end

-- Nothing tracked.
watched = {}
look()
check(not frame:IsShown() and Module:ItemCount() == 0, "nothing tracked, nothing shown")
check(#removed == 0, "the tracked quests are never changed on their own")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))

-- Standing aside

local built = 0
Module.BuildDisplay = function()
	built = built + 1
end
env.Questie = { db = { profile = { trackerEnabled = true } } }
Module:OnEnable()
env.Questie = false
env.InputUtil.IsGamepadUIEnabled = function()
	return true
end
Module:OnEnable()
C.QuestTracker.Enable = false
env.InputUtil.IsGamepadUIEnabled = function()
	return false
end
Module:OnEnable()
check(built == 0, "stands aside for Questie's tracker, the Gamepad UI and the switch")
