--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/Quest.lua
	Purpose:
		Hands-off questing, part of the Automation module. This file owns the shared
		helpers (pause key, NPC blocklist, the accept and turn-in tests, holds) and
		the event wiring. The handlers live in Accept.lua, TurnIn.lua and Gossip.lua,
		and QuestExceptions.lua lists what is always left to you.

		Each window is handled one quest at a time. Picking a quest swaps the window,
		so the next one is handled when the NPC shows its list again.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local gmatch = string.gmatch
local match = string.match
local tonumber = tonumber
local tostring = tostring
local tconcat = table.concat
local tsort = table.sort
local pairs = pairs
local ipairs = ipairs
local next = next
local _G = _G
local IsSecret = K.IsSecret
local GetTime = GetTime
local IsShiftKeyDown = IsShiftKeyDown
local IsControlKeyDown = IsControlKeyDown
local IsAltKeyDown = IsAltKeyDown
local UnitGUID = UnitGUID
local UnitName = UnitName
local UnitIsPlayer = UnitIsPlayer
local C_QuestLog = C_QuestLog
local C_Timer = C_Timer
local Item = Item

-- NONE turns the pause off entirely.
local function KeyHeld()
	local key = C.AutoQuest.PauseKey
	if key == "SHIFT" then
		return IsShiftKeyDown()
	elseif key == "CTRL" then
		return IsControlKeyDown()
	elseif key == "ALT" then
		return IsAltKeyDown()
	end
	return false
end

-- Holding the key as you open an NPC pauses the whole visit, so letting go does
-- not accept the quest you are reading. The visit ends once the gossip and
-- quest windows are both closed, or after VISIT_TIMEOUT seconds.
local VISIT_TIMEOUT = 120
local pausedAt, pausedNPC

function Module:IsPaused()
	if KeyHeld() then
		return true
	end
	if pausedAt and GetTime() - pausedAt > VISIT_TIMEOUT then
		pausedAt = nil
	end
	return pausedAt ~= nil
end

-- The GUID of the NPC the open window belongs to, or nil when there is none or
-- it is secret.
local function VisitNPC()
	local guid = UnitGUID("npc")
	if not IsSecret(guid) and guid then
		return guid
	end
end

-- Called by every NPC window handler as it opens. A pause belongs to the NPC it
-- was started at, so opening another one without the key ends it.
function Module:StartVisit()
	local npc = VisitNPC()
	if KeyHeld() then
		pausedAt, pausedNPC = GetTime(), npc
	elseif pausedAt and npc and pausedNPC and npc ~= pausedNPC then
		pausedAt, pausedNPC = nil, nil
	end
end

local function WindowOpen(name)
	local frame = _G[name]
	return frame and frame:IsShown()
end

-- Runs on GOSSIP_CLOSED and QUEST_FINISHED. Picking a quest from a gossip list
-- closes one window and opens the other only once the server answers, so the
-- check waits VISIT_GRACE seconds.
local VISIT_GRACE = 2

function Module:EndVisit()
	if not pausedAt then
		return
	end
	C_Timer.After(VISIT_GRACE, function()
		if not WindowOpen("GossipFrame") and not WindowOpen("QuestFrame") then
			pausedAt, pausedNPC = nil, nil
		end
	end)
end

-- A questID that is nil, zero, or a secret value is never safe to act on.
function Module:ValidQuest(questID)
	return not IsSecret(questID) and questID and questID ~= 0
end

-- NPC blocklist

-- The NPC the open gossip or quest window belongs to, or nil for a player, an
-- object, or a GUID the client keeps secret.
function Module:GetNPCID()
	local guid = UnitGUID("npc")
	if IsSecret(guid) or not guid then
		return nil
	end
	local unitType, id = match(guid, "^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)")
	if unitType == "Creature" or unitType == "Vehicle" then
		return tonumber(id)
	end
	return nil
end

-- The list is stored as the text the config editbox shows, so parse it again
-- only when that text changes.
local blockedText, blockedSet
local function GetBlockedSet()
	local text = C.AutoQuest.BlockedNPCs or ""
	if text ~= blockedText then
		blockedText = text
		blockedSet = {}
		for id in gmatch(text, "%d+") do
			blockedSet[tonumber(id)] = true
		end
	end
	return blockedSet
end

function Module:IsBlockedNPC()
	local npcID = self:GetNPCID()
	return npcID and GetBlockedSet()[npcID] or false
end

-- Add or remove the NPC you are talking to. Run from /kk questblock.
function Module:ToggleBlockedNPC()
	local npcID = self:GetNPCID()
	if not npcID then
		K.Print(L["Talk to an NPC first, then run this again."])
		return
	end

	local set = GetBlockedSet()
	local nowBlocked = not set[npcID]
	local ids = {}
	for id in pairs(set) do
		if id ~= npcID then
			ids[#ids + 1] = id
		end
	end
	if nowBlocked then
		ids[#ids + 1] = npcID
	end
	tsort(ids)
	for i = 1, #ids do
		ids[i] = tostring(ids[i])
	end
	K:SetConfig({ "AutoQuest", "BlockedNPCs" }, tconcat(ids, ", "))

	local name = UnitName("npc")
	if IsSecret(name) or not name then
		name = tostring(npcID)
	end
	if nowBlocked then
		-- The options list shows this name, since the game cannot look one up
		-- from an NPC ID.
		if K.RememberNPCName then
			K.RememberNPCName(npcID, name)
			K.RememberNPCDisplay(npcID, "npc")
		end
		K.Print(L["Auto quest now ignores %s."], K.ColorText("highlight", name))
	else
		K.Print(L["Auto quest works with %s again."], K.ColorText("highlight", name))
	end
end

-- Tests shared by the handlers

function Module:CanAutomate(atNPC)
	if atNPC then
		self:StartVisit()
	end
	return not self:IsPaused() and not self:IsBlockedNPC()
end

-- A party member offering a quest shows up as a player in the quest window.
function Module:IsSharedQuest()
	local isPlayer = UnitIsPlayer("npc")
	return not IsSecret(isPlayer) and isPlayer or false
end

-- Daily, weekly and other repeatable quests. The flags come from the list entry
-- when there is one, otherwise from the open quest window and the quest log.
function Module:IsRepeatable(questID, frequency, isRepeatable)
	if isRepeatable or (frequency and frequency ~= 0) then
		return true
	end
	-- A list entry that carried its flags has already answered. While a list is
	-- showing, the open quest window belongs to some other quest.
	if frequency ~= nil or isRepeatable ~= nil then
		return false
	end
	-- Neither is in this client's API documentation, so each is used only where
	-- it exists.
	local daily, weekly = _G.QuestIsDaily, _G.QuestIsWeekly
	if (daily and daily()) or (weekly and weekly()) then
		return true
	end
	return C_QuestLog.IsRepeatableQuest(questID) or false
end

function Module:IsQuestLogFull()
	local _, numQuests = C_QuestLog.GetNumQuestLogEntries()
	local maxQuests = C_QuestLog.GetMaxNumQuestsCanAccept()
	return numQuests and maxQuests and numQuests >= maxQuests or false
end

-- Why each kind of quest in QuestExceptions.lua is left to you, and at which end.
local RISKS = {
	fight = { accept = true, text = L["it starts an escort, a fight or a timed event"] },
	choice = { accept = true, turnIn = true, text = L["it rules out another path"] },
	rep = { turnIn = true, text = L["it costs reputation with another faction"] },
	mount = { turnIn = true, text = L["you pick a mount as the reward"] },
}

-- The entry above when this quest is left to you at this stage ("accept" or
-- "turnIn"), or nil.
local function GetRisk(questID, stage)
	if not C.AutoQuest.SkipRisky or not Module.RiskyQuests then
		return nil
	end
	local reason = Module.RiskyQuests[questID]
	local risk = reason and RISKS[reason]
	return risk and risk[stage] and risk or nil
end

-- Said once per quest and stage, and only from the quest's own page.
local notedRisks = {}
function Module:NoteRisk(questID, stage)
	if not self:ValidQuest(questID) then
		return
	end
	local risk = GetRisk(questID, stage)
	local key = stage .. ":" .. questID
	if risk and not notedRisks[key] then
		notedRisks[key] = true
		K.Print(L["Auto quest left %s to you because %s."], K.ColorText("highlight", self.QuestName(questID)), risk.text)
	end
end

-- isTrivial, frequency and isRepeatable are the list entry's own flags when the
-- caller has them. hasStarted is for an escort a party member already set off,
-- where waiting would leave you out.
function Module:ShouldAccept(questID, isTrivial, frequency, isRepeatable, hasStarted)
	if not C.AutoQuest.Accept or not self:ValidQuest(questID) then
		return false
	end
	if C_QuestLog.IsWorldQuest(questID) then
		return false
	end
	local risk = GetRisk(questID, "accept")
	if risk and not (hasStarted and risk == RISKS.fight) then
		return false
	end
	if C.AutoQuest.IgnoreTrivial then
		if isTrivial == nil then
			isTrivial = C_QuestLog.IsQuestTrivial(questID)
		end
		if isTrivial then
			return false
		end
	end
	if not C.AutoQuest.Repeatable and self:IsRepeatable(questID, frequency, isRepeatable) then
		return false
	end
	return not self:IsQuestLogFull()
end

-- Gray quests are always handed in, since you already hold them. Repeatable
-- ones usually eat materials, so they follow their toggle.
function Module:ShouldTurnIn(questID, frequency, isRepeatable)
	if not C.AutoQuest.TurnIn or not self:ValidQuest(questID) or GetRisk(questID, "turnIn") then
		return false
	end
	if not C.AutoQuest.Repeatable then
		if self:IsRepeatable(questID, frequency, isRepeatable) then
			return false
		end
		-- A turn-in for a quest you are not on is a repeatable donation (cloth,
		-- scourgestones), which the NPC's list does not flag. The log index would
		-- miss a quest under a collapsed zone header.
		local onQuest = C_QuestLog.IsOnQuest
		if onQuest and not onQuest(questID) then
			return false
		end
	end
	return not self:IsLeftToPlayer(questID)
end

-- Quests left for you to finish by hand: a gold cost, a reward to choose, or
-- nothing worth taking. The NPC's list passes over them. Kept with the settings
-- that decided it, so a changed setting gives each another look.
local leftAlone = {}

local function TurnInSettings()
	local cfg = C.AutoQuest
	return tostring(cfg.RewardMode) .. tostring(cfg.SkipGoldCost) .. tostring(cfg.PreferUpgrades)
end

function Module:LeaveToPlayer(questID)
	if self:ValidQuest(questID) then
		leftAlone[questID] = TurnInSettings()
	end
end

function Module:IsLeftToPlayer(questID)
	return questID ~= nil and leftAlone[questID] == TurnInSettings()
end

-- Failure guard

-- The game refuses a turn-in with full bags, then shows the NPC's window again,
-- which would loop. A refusal puts the quest on hold until what blocked it
-- changes. An unknown refusal is caught by the limit on repeated tries.

local GetTitleText = GetTitleText
local C_Container = C_Container
local strfind = string.find
local gsub = string.gsub

local ATTEMPT_WINDOW = 15 -- seconds in which repeated tries count together
local ATTEMPT_LIMIT = 2 -- tries of one action on one quest inside that window
local ERROR_WINDOW = 3 -- seconds after an action that a refusal is pinned on it
local HOLD_TIMEOUT = 60 -- a hold with no clearing event lifts after this long

-- Why a quest is on hold, each with the change that lifts it.
local BAGS, MONEY, ITEMS, OTHER, REPEAT = "bags", "money", "items", "other", "repeat"

local attempts = {} -- "kind:questID" -> { count, first }
local holds = {} -- questID -> { reason, at, free }
local lastAction -- { kind, questID, at }

-- A format string from the client turned into a plain Lua pattern.
local function ToPattern(text)
	if not text then
		return nil
	end
	text = gsub(text, "([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
	-- One %s or %d in the client string stands for the quest name or a count.
	text = gsub(text, "%%[sd]", ".+")
	return "^" .. text .. "$"
end

-- Refusal messages and the hold each one means.
local REFUSALS = {
	{ _G.ERR_INV_FULL, BAGS },
	{ _G.ERR_BAG_FULL, BAGS },
	{ _G.ERR_ITEM_MAX_COUNT, BAGS },
	{ _G.ERR_QUEST_FAILED_BAG_FULL_S, BAGS },
	{ _G.ERR_QUEST_FAILED_MAX_COUNT_S, BAGS },
	{ _G.ERR_QUEST_FAILED_NOT_ENOUGH_MONEY, MONEY },
	{ _G.ERR_QUEST_FAILED_MISSING_ITEMS, ITEMS },
	{ _G.ERR_QUEST_LOG_FULL, OTHER },
	{ _G.ERR_QUEST_FAILED_S, OTHER },
	{ _G.ERR_QUEST_FAILED_LOW_LEVEL, OTHER },
	{ _G.ERR_QUEST_FAILED_TOO_MANY_DAILY_QUESTS_I, OTHER },
}
for _, entry in ipairs(REFUSALS) do
	entry[3] = ToPattern(entry[1])
end

local HOLD_TEXT = {
	[BAGS] = L["your bags are full"],
	[MONEY] = L["it costs more gold than you have"],
	[ITEMS] = L["the required items are not in your bags"],
	[OTHER] = L["the game refused it"],
	[REPEAT] = L["it kept coming back without going through"],
}

-- Free slots in the ordinary bags, the ones a quest reward can land in.
local function FreeBagSlots()
	local free = 0
	for bag = 0, 4 do
		local slots, family = C_Container.GetContainerNumFreeSlots(bag)
		if slots and family == 0 then
			free = free + slots
		end
	end
	return free
end
Module.FreeBagSlots = FreeBagSlots

local function QuestName(questID)
	local title = C_QuestLog.GetTitleForQuestID and C_QuestLog.GetTitleForQuestID(questID)
	if IsSecret(title) or not title then
		title = GetTitleText and GetTitleText()
	end
	if IsSecret(title) or not title or title == "" then
		title = tostring(questID)
	end
	return title
end
Module.QuestName = QuestName

-- Says so once per quest and reason.
function Module:HoldQuest(questID, reason)
	if not self:ValidQuest(questID) then
		return
	end
	local current = holds[questID]
	holds[questID] = { reason = reason, at = GetTime(), free = FreeBagSlots() }
	if not current or current.reason ~= reason then
		K.Print(L["Auto quest paused %s because %s. It picks up again once that changes."], K.ColorText("highlight", QuestName(questID)), HOLD_TEXT[reason] or HOLD_TEXT[OTHER])
	end
end

-- A hold past its timeout lifts here.
function Module:IsHeld(questID)
	local hold = questID and holds[questID]
	if not hold then
		return false
	end
	if GetTime() - hold.at > HOLD_TIMEOUT then
		holds[questID] = nil
		return false
	end
	return true
end

-- Records an action on a quest before it is taken. Returns false when the quest
-- is on hold or has had this action ATTEMPT_LIMIT times in the window.
function Module:TryAction(kind, questID)
	if not self:ValidQuest(questID) or self:IsHeld(questID) then
		return false
	end
	local now = GetTime()
	local key = kind .. ":" .. questID
	local record = attempts[key]
	if record and now - record.first > ATTEMPT_WINDOW then
		record = nil
	end
	if not record then
		record = { count = 0, first = now }
		attempts[key] = record
	end
	if record.count >= ATTEMPT_LIMIT then
		-- It keeps coming back without a refusal that is known here.
		self:HoldQuest(questID, REPEAT)
		return false
	end
	record.count = record.count + 1
	lastAction = { kind = kind, questID = questID, at = now }
	return true
end

function Module:ForgetQuest(questID)
	if not questID then
		return
	end
	holds[questID] = nil
	leftAlone[questID] = nil
	for _, kind in ipairs({ "accept", "select", "progress", "reward" }) do
		attempts[kind .. ":" .. questID] = nil
	end
	if lastAction and lastAction.questID == questID then
		lastAction = nil
	end
end

-- A refusal right after an action is pinned on that quest.
function Module:OnQuestError(_, _, message)
	if not lastAction or IsSecret(message) or not message then
		return
	end
	if GetTime() - lastAction.at > ERROR_WINDOW then
		return
	end
	for _, entry in ipairs(REFUSALS) do
		if entry[3] and strfind(message, entry[3]) then
			local questID = lastAction.questID
			lastAction = nil
			self:HoldQuest(questID, entry[2])
			return
		end
	end
end

-- Bag holds lift when a slot opens up compared to when the hold began, item
-- holds on any bag change.
function Module:OnBagsChanged()
	if not next(holds) then
		return
	end
	local free = FreeBagSlots()
	for questID, hold in pairs(holds) do
		if (hold.reason == BAGS and free > hold.free) or hold.reason == ITEMS then
			holds[questID] = nil
		end
	end
end

function Module:OnMoneyChanged()
	for questID, hold in pairs(holds) do
		if hold.reason == MONEY then
			holds[questID] = nil
		end
	end
end

function Module:OnQuestDone(_, questID)
	self:ForgetQuest(questID)
end

-- Item values are needed to pick the best reward, and may not be cached.
function Module:WaitForItemData(itemID, callback)
	Item:CreateFromItemID(itemID):ContinueOnItemLoad(callback)
end

local function RegisterQuests(self)
	if self.SetupAccept then
		self:SetupAccept()
	end
	if self.SetupTurnIn then
		self:SetupTurnIn()
	end
	-- Refusals, and the changes that lift a hold.
	self:RegisterEvent("UI_ERROR_MESSAGE", "OnQuestError")
	self:RegisterEvent("BAG_UPDATE_DELAYED", "OnBagsChanged")
	self:RegisterEvent("PLAYER_MONEY", "OnMoneyChanged")
	self:RegisterEvent("QUEST_TURNED_IN", "OnQuestDone")
	self:RegisterEvent("QUEST_ACCEPTED", "OnQuestDone")
	self:RegisterEvent("GOSSIP_CLOSED", "EndVisit")
	self:RegisterEvent("QUEST_FINISHED", "EndVisit")
end

-- Called from the Automation module's OnEnable and again when the option
-- changes.
function Module:SetupQuests()
	if not C.AutoQuest.Enable then
		if self:StopFeature("AutoQuest") and self.StopTurnIn then
			self:StopTurnIn()
		end
		return
	end

	-- The quest APIs need a moment to settle after login. The option can be
	-- switched off again in that second.
	C_Timer.After(1, function()
		if C.AutoQuest.Enable then
			self:StartFeature("AutoQuest", RegisterQuests)
		end
	end)
end
