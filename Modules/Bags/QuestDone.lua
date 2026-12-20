--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Bags/QuestDone.lua
	Purpose:
		Quest items no quest still needs: a quest starter whose quest is already
		done, or a "Quest Item" no quest in the log asks for. The bag fades them
		and the search word "done" finds them. Nothing is ever sold, moved or
		deleted for it, the player decides.

		What the log still needs comes from two places: the items each quest owns
		(what abandoning it would take away, C_QuestLog.GetAbandonQuestItems) and
		the objective lines, which name the items to collect ("Gnoll Paw: 3/8").
-----------------------------------------------------------------------------]]

local K, C = KkthnxUI[1], KkthnxUI[2]

local Module = K:GetModule("Bags", true)
if not Module then
	return
end

local ipairs = ipairs
local type = type
local tonumber = tonumber
local find = string.find
local wipe = wipe
local IsSecret = K.IsSecret or function()
	return false
end

local QuestDone = {}
Module.QuestDone = QuestDone

-- Enum.ItemBind.Quest, the "Quest Item" binding.
local BIND_QUEST = 4

-- What the quest log needs, rebuilt when it goes stale. known stays false until
-- the log has been read once after login, so a log that has not reached the
-- client yet never makes every quest item look finished.
local needs = { owned = {}, lines = {}, known = false }

-- ---------------------------------------------------------------------------
-- Pure classification
-- ---------------------------------------------------------------------------

-- item: { itemID, name, quest = ItemQuestInfo or nil, bindType }
-- log: { owned = { itemID = true }, lines = { "objective text" }, known = bool }
-- completed(questID): whether that quest is already turned in.
-- True only when the item is surely no longer needed. Anything unknown is needed.
function QuestDone.Classify(item, log, completed)
	if type(item) ~= "table" or type(item.itemID) ~= "number" then
		return false
	end
	local quest = type(item.quest) == "table" and item.quest or nil
	local starts = quest and quest.questID
	if type(starts) == "number" and starts > 0 then
		-- A starter. Done once its quest is turned in, never while it is in the log.
		if quest.isActive then
			return false
		end
		return completed ~= nil and completed(starts) == true
	end
	-- Only the "Quest Item" binding. Turn-in items (scourgestones, insignia) are
	-- quest class too but feed quests that are not in the log yet.
	if item.bindType ~= BIND_QUEST then
		return false
	end
	if not (log and log.known) then
		return false
	end
	if log.owned[item.itemID] then
		return false
	end
	local name = item.name
	if type(name) ~= "string" or name == "" then
		return false
	end
	for _, text in ipairs(log.lines) do
		if find(text, name, 1, true) then
			return false
		end
	end
	return true
end

-- ---------------------------------------------------------------------------
-- Reading the quest log
-- ---------------------------------------------------------------------------

-- Two halves go stale apart. The objective lines change on every kill or loot
-- tick and are cheap to read. The items each quest owns only change when a
-- quest is accepted, removed or turned in, and reading them moves the game's
-- quest selection, so that sweep runs only then, and only with the bags open.
local linesStale, ownedStale = true, true
-- How long after a refused sweep (combat, the abandon prompt) to try again.
QuestDone.RETRY = 2

local function QL(name)
	local api = C_QuestLog
	local fn = type(api) == "table" and api[name]
	return type(fn) == "function" and fn or nil
end

local function Completed(questID)
	local fn = QL("IsQuestFlaggedCompleted")
	return fn ~= nil and fn(questID) == true
end

-- The quest ids in the log, with their log index.
local function LogQuests()
	local count, getInfo = QL("GetNumQuestLogEntries"), QL("GetInfo")
	local out = {}
	if not (count and getInfo) then
		return nil
	end
	local entries = count()
	if type(entries) ~= "number" or IsSecret(entries) then
		return nil
	end
	for i = 1, entries do
		local info = getInfo(i)
		local questID = type(info) == "table" and not info.isHeader and info.questID or nil
		if type(questID) == "number" and not IsSecret(questID) and questID > 0 then
			out[#out + 1] = { index = i, questID = questID }
		end
	end
	return out
end

local function ReadLines(quests)
	local objectives = QL("GetQuestObjectives")
	local lines = needs.lines
	wipe(lines)
	for _, quest in ipairs(quests) do
		for _, objective in ipairs(objectives and objectives(quest.questID) or {}) do
			local text = type(objective) == "table" and objective.text
			if type(text) == "string" and text ~= "" and not IsSecret(text) then
				lines[#lines + 1] = text
			end
		end
	end
	linesStale = false
end

local function BagsOpen()
	local f = Module.BagFrame
	return f ~= nil and f:IsShown() and true or false
end

-- Asking for a quest's own items means picking it as the quest to abandon, the
-- way the game's abandon button does. Not while the game's own abandon prompt is
-- up, where it would swap the quest that prompt abandons, and not in combat.
local function CanAskOwnedItems()
	if InCombatLockdown() then
		return false
	end
	if StaticPopup_Visible and (StaticPopup_Visible("ABANDON_QUEST") or StaticPopup_Visible("ABANDON_QUEST_WITH_ITEMS")) then
		return false
	end
	return QL("SetSelectedQuest") and QL("GetSelectedQuest") and QL("SetAbandonQuest") and QL("GetAbandonQuestItems") and true or false
end

-- The usable item a quest shows on the tracker (GetQuestLogSpecialItemInfo).
-- No state is touched, so this is read on every pass.
local function SpecialItem(index)
	if not GetQuestLogSpecialItemInfo then
		return nil
	end
	local link = GetQuestLogSpecialItemInfo(index)
	if type(link) ~= "string" or IsSecret(link) then
		return nil
	end
	return tonumber(link:match("item:(%d+)"))
end

local function SweepOwned(quests, owned)
	local selectQuest, setAbandon, items = QL("SetSelectedQuest"), QL("SetAbandonQuest"), QL("GetAbandonQuestItems")
	for _, quest in ipairs(quests) do
		selectQuest(quest.questID)
		setAbandon()
		for _, itemID in ipairs(items() or {}) do
			if type(itemID) == "number" then
				owned[itemID] = true
			end
		end
	end
end

local function CanReadOwned()
	return BagsOpen() and CanAskOwnedItems()
end

-- Read every quest's own items. Returns false when it could not run now.
local function ReadOwned(quests)
	if not CanReadOwned() then
		return false
	end
	local selected = QL("GetSelectedQuest")()
	local abandoning = QL("GetAbandonQuest") and QL("GetAbandonQuest")() or nil
	local owned = {}
	local ok, err = pcall(SweepOwned, quests, owned)
	-- Always put back what the player had picked, error or not. A leftover
	-- abandon target with nothing pending is the same state the game's own
	-- abandon step (QuestMapQuestOptions_AbandonQuest) leaves behind.
	local selectQuest, setAbandon = QL("SetSelectedQuest"), QL("SetAbandonQuest")
	if type(abandoning) == "number" and abandoning > 0 then
		selectQuest(abandoning)
		setAbandon()
	end
	if type(selected) == "number" then
		selectQuest(selected)
	end
	if not ok then
		geterrorhandler()(err)
		return false
	end
	needs.owned = owned
	ownedStale = false
	return true
end

function QuestDone.Rebuild()
	local quests = LogQuests()
	if not quests then
		return
	end
	ReadLines(quests)
	if ownedStale then
		ReadOwned(quests)
	end
	-- Usable quest items join the owned list each pass, even when the sweep had
	-- to wait, so a quest's own tracker item is never taken for finished.
	for _, quest in ipairs(quests) do
		local itemID = SpecialItem(quest.index)
		if itemID then
			needs.owned[itemID] = true
		end
	end
	-- Only a fresh owned list makes "nothing asks for it" mean anything. Until
	-- then every quest-bound item reads as needed.
	needs.known = not ownedStale
end

-- When the owned items could not be asked for. While that stands, one read a
-- frame is enough, since a relayout asks for every quest item in the bags.
local refusedAt

-- lines: objective text changed; owned: the set of quests changed.
function QuestDone.MarkStale(what)
	if what ~= "owned" then
		linesStale = true
	end
	if what ~= "lines" then
		ownedStale = true
	end
end

-- Whether the item in a bag slot is a quest item no quest still needs.
-- quest (optional) is the slot's GetContainerItemQuestInfo when already read.
function Module:IsQuestItemDone(bag, slot, info, quest)
	if not info then
		return false
	end
	local itemID = info.itemID
	if type(itemID) ~= "number" or IsSecret(itemID) then
		return false
	end
	if type(quest) ~= "table" and C_Container.GetContainerItemQuestInfo then
		quest = C_Container.GetContainerItemQuestInfo(bag, slot)
	end
	local name, bindType
	if C_Item and C_Item.GetItemInfo then
		local itemName, _, _, _, _, _, _, _, _, _, _, _, _, bind = C_Item.GetItemInfo(info.hyperlink or itemID)
		name, bindType = itemName, bind
	end
	if IsSecret(name) then
		name = nil
	elseif not name and not IsSecret(info.itemName) and type(info.itemName) == "string" then
		name = info.itemName
	end
	-- Only read the log when an item could need it.
	if bindType == BIND_QUEST and needs.loaded and (linesStale or ownedStale) and (linesStale or refusedAt ~= GetTime() or CanReadOwned()) then
		QuestDone.Rebuild()
		refusedAt = ownedStale and GetTime() or nil
	end
	return QuestDone.Classify({ itemID = itemID, name = name, quest = quest, bindType = bindType }, needs, Completed)
end

-- The fade on the bag buttons, read by ApplySearch in Core.lua.
function Module:ShouldFadeQuestDone()
	return C.Bags.FadeQuestDone == true
end

function Module:SetupQuestDone()
	local function Refresh(what)
		QuestDone.MarkStale(what)
		if BagsOpen() then
			Module:MarkDirty()
		end
	end
	-- The log reaches the client a moment after login. Its first update is the
	-- earliest moment a read means anything.
	self:RegisterEvent("QUEST_LOG_UPDATE", function()
		if not needs.loaded then
			needs.loaded = true
			Refresh()
		end
	end)
	self:RegisterEvent("QUEST_ACCEPTED", function()
		Refresh()
	end)
	self:RegisterEvent("QUEST_REMOVED", function()
		Refresh()
	end)
	self:RegisterEvent("QUEST_TURNED_IN", function()
		Refresh()
	end)
	-- Objective ticks only touch the cheap half. They move no item, so only the
	-- fade and a running search look again, once for a burst.
	local function LookAgain()
		Module:DropSearchFacts()
	end
	self:RegisterUnitEvent("UNIT_QUEST_LOG_CHANGED", function()
		QuestDone.MarkStale("lines")
		K.Coalesce("Bags.QuestTick", 0, LookAgain)
	end, "player")
	-- A sweep that had to wait (combat, the abandon prompt) tries again when the
	-- bags are open and the reason is gone.
	local function Retry()
		if ownedStale and needs.loaded and BagsOpen() then
			K.Coalesce("QuestDone.Retry", QuestDone.RETRY, function()
				if ownedStale and BagsOpen() then
					Module:MarkDirty()
				end
			end)
		end
	end
	self:RegisterEvent("PLAYER_REGEN_ENABLED", Retry)
	if self.BagFrame then
		self.BagFrame:HookScript("OnShow", Retry)
	end
end
