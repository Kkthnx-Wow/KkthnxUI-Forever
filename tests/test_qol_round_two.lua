-- QoL fixes: old quests stay quiet after a reload in a fight, a declined invite
-- closes the role window too, a log we started ends with the option, loot counts
-- the slots the same corpse already fills, and the sparkle setting waits for
-- combat to end.
local env = sandbox.env
local now, combat = 1000, false
env.GetTime = function()
	return now
end
env.InCombatLockdown = function()
	return combat
end

local said = {}
env.C_ChatInfo = {
	SendChatMessage = function(text)
		said[#said + 1] = text
	end,
}
local quests = { { questID = 11, complete = true } }
env.C_QuestLog = {
	GetNumQuestLogEntries = function()
		return #quests
	end,
	GetInfo = function(i)
		return quests[i]
	end,
	IsWorldQuest = function()
		return false
	end,
	IsComplete = function(id)
		for _, quest in ipairs(quests) do
			if quest.questID == id then
				return quest.complete
			end
		end
	end,
	GetTitleForQuestID = function(id)
		return "Quest" .. id
	end,
}
env.GetQuestLink = function()
	return nil
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.GroupChannel = function()
	return "PARTY"
end
K.ChatLocked = function()
	return false
end
K.IsKnownPlayer = function(guid)
	return guid == "friend"
end
local deferred = {}
K.DeferCombat = function(key, fn)
	deferred[key] = fn
end
local printed = {}
K.Print = function(text)
	printed[#printed + 1] = text
end
sandbox:load("Modules/QoL/Core.lua")
local QoL = sandbox:module("QoL")

-- ---------------------------------------------------------------------------
-- QuestAnnounce: the module starts minutes after the file was loaded
-- ---------------------------------------------------------------------------
sandbox:load("Modules/QoL/QuestAnnounce.lua")
now = now + 600
QoL:SetupQuestAnnounce()
sandbox:runTimers()
check(#said == 0, "a quest finished long ago is not announced, got " .. tostring(said[1]))
now = now + 60
quests[2] = { questID = 12, complete = true }
sandbox:fire("QUEST_LOG_UPDATE")
sandbox:runTimers()
check(#said == 1 and said[1]:find("Quest12", 1, true), "a quest finished now is")

-- ---------------------------------------------------------------------------
-- BlockInvites
-- ---------------------------------------------------------------------------
local declined, hidden, refused = 0, {}, {}
local waiting = {}
env.DeclineGroup = function()
	declined = declined + 1
end
env.StaticPopup_Hide = function(which)
	hidden[which] = true
end
env.StaticPopupSpecial_Hide = function(frame)
	hidden[frame] = true
end
env.LFGInvitePopup = env.CreateFrame("Frame", "LFGInvitePopup")
env.C_LFGList = {}
env.LayerWeaver = false
env.GetNextPendingInviteConfirmation = function()
	return waiting[1]
end
env.GetInviteConfirmationInfo = function(invite)
	return 1, "Name", invite
end
env.RespondToInviteConfirmation = function(invite, accept)
	refused[#refused + 1] = { invite, accept }
	table.remove(waiting, 1)
end
env.UpdateInviteConfirmationDialogs = function() end
C.QoL.BlockRequests = true
local sharer, sharedDeclined = nil, 0
env.DeclineQuest = function()
	sharedDeclined = sharedDeclined + 1
end
env.UnitIsPlayer = function()
	return true
end
env.UnitGUID = function()
	return sharer
end
sandbox:load("Modules/QoL/BlockInvites.lua")
QoL:SetupBlockInvites()
sandbox:fire("PARTY_INVITE_REQUEST", "Stranger", true, false, false, false, false, "stranger")
check(declined == 1 and hidden.PARTY_INVITE and hidden[env.LFGInvitePopup], "a declined invite closes the popup and the role window")
local realPrint, lines = K.Print, 0
K.Print = function()
	lines = lines + 1
end
sandbox:fire("PARTY_INVITE_REQUEST", "Stranger", true, false, false, false, false, "stranger")
check(declined == 2 and lines == 0, "the same player again is declined without another line")
sandbox:fire("PARTY_INVITE_REQUEST", "Other", true, false, false, false, false, "stranger2")
check(declined == 3 and lines == 1, "someone else gets a line")
K.Print = realPrint
check(K.DeclinesInvite("Stranger", "stranger") and not K.DeclinesInvite("Friend", "friend"), "the away screen can ask who is turned away")

waiting = { "stranger1" }
env.UpdateInviteConfirmationDialogs()
check(#refused == 0, "not from inside the game's own call")
sandbox:runTimers()
check(#refused == 1 and refused[1][2] == false, "a waiting request opened without an event is refused")
waiting = { "friend" }
env.UpdateInviteConfirmationDialogs()
sandbox:runTimers()
check(#refused == 1, "a friend's request stays for you")

-- A shared quest from someone the game will not name.
C.QoL.BlockSharedQuests = true
sandbox:fire("QUEST_DETAIL")
check(sharedDeclined == 0, "a quest shared by someone unknown to the game is left to you")
sharer = "friend"
sandbox:fire("QUEST_DETAIL")
check(sharedDeclined == 0, "so is a friend's")
sharer = "stranger"
sandbox:fire("QUEST_DETAIL")
check(sharedDeclined == 1, "a stranger's is declined")
C.QoL.BlockSharedQuests = false

-- ---------------------------------------------------------------------------
-- AutoLog
-- ---------------------------------------------------------------------------
local logging, instance, refuse = false, "raid", false
-- A refused call answers nil and changes nothing, also when it only asks.
env.LoggingCombat = function(on)
	if refuse then
		return nil
	end
	if on ~= nil then
		logging = on
	end
	return logging
end
env.C_ChatInfo = {
	IsLoggingCombat = function()
		return logging, true
	end,
}
env.GetInstanceInfo = function()
	return "Place", instance
end
env.GetCVar = function()
	return "1"
end
env.SetCVar = function() end
sandbox:load("Modules/QoL/AutoLog.lua")
C.QoL.AutoLog = true
refuse = true
QoL:SetupAutoLog()
sandbox:runTimers()
check(not logging and not K.DB.autoLogStarted, "a refused start claims nothing")
refuse = false
sandbox:runTimers()
sandbox:runTimers()
check(logging and K.DB.autoLogStarted, "starting inside a raid starts the log with no zone event")
QoL:RestoreAutoLog()
check(logging, "with the option on it runs on")
C.QoL.AutoLog = false
refuse, printed = true, {}
QoL:RestoreAutoLog()
check(logging and K.DB.autoLogStarted and #printed == 0, "a refused stop says nothing and is remembered")
refuse = false
sandbox:runTimers()
check(not logging and not K.DB.autoLogStarted, "with the option off, our log is stopped")
logging = true
QoL:RestoreAutoLog()
check(logging, "a log the player started is left alone")
-- Ours is running, the player turns it off and on again.
logging, K.DB.autoLogStarted, C.QoL.AutoLog = true, true, true
QoL:SetupAutoLog()
env.LoggingCombat(false)
env.LoggingCombat(true)
instance = "none"
sandbox:fire("ZONE_CHANGED_NEW_AREA")
for _ = 1, 4 do
	sandbox:runTimers()
end
check(logging, "also one started after turning ours off")

-- ---------------------------------------------------------------------------
-- FastLoot
-- ---------------------------------------------------------------------------
local loot, free, taken, herbFree = {}, 1, {}, 0
local stacks = {} -- the cloth stacks in the backpack
env.Enum = { LootSlotType = { Item = 1 }, BagIndex = { ReagentBag = 5 } }
env.IsInGroup = function()
	return false
end
env.GetNumLootItems = function()
	return #loot
end
env.GetLootSlotInfo = function(i)
	return nil, nil, loot[i].count, nil, 1, false
end
env.GetLootSlotType = function()
	return 1
end
env.GetLootSlotLink = function(i)
	return loot[i].link
end
env.LootSlot = function(i)
	taken[#taken + 1] = loot[i].link
end
env.C_Item = {
	GetItemInfo = function(link)
		return nil, nil, nil, nil, nil, nil, nil, link == "cloth" and 20 or 1
	end,
	GetItemCount = function(link)
		local total = 0
		for _, count in ipairs(link == "cloth" and stacks or {}) do
			total = total + count
		end
		return total
	end,
	GetItemInfoInstant = function(link)
		return link == "cloth" and 7 or 8
	end,
	GetItemFamily = function(link)
		return link == "herb" and 32 or 0
	end,
}
env.C_Container = {
	GetContainerNumFreeSlots = function(bag)
		if bag == 5 then
			return herbFree, 32
		end
		return bag == 0 and free or 0, 0
	end,
	GetContainerNumSlots = function(bag)
		return bag == 0 and #stacks or 0
	end,
	GetContainerItemID = function()
		return 7
	end,
	GetContainerItemInfo = function(_, slot)
		return { stackCount = stacks[slot] }
	end,
}
sandbox:load("Modules/QoL/FastLoot.lua")
C.QoL.FastLoot = true
QoL:SetupFastLoot()
local function Open(items)
	now = now + 10
	loot, taken, printed = items, {}, {}
	sandbox:fire("LOOT_READY", true)
end
Open({ { link = "sword", count = 1 }, { link = "axe", count = 1 } })
check(#taken == 1 and taken[1] == "axe", "one free slot takes one item, not both, got " .. #taken)
check(#printed == 1, "and the full bags are told")
Open({ { link = "cloth", count = 3 }, { link = "cloth", count = 4 } })
check(#taken == 2, "a second stack of the same item shares the new slot")
free, stacks = 0, { 15 }
Open({ { link = "cloth", count = 3 }, { link = "cloth", count = 4 } })
check(#taken == 1, "a started stack with room for 5 takes 4 and not 3 more")
stacks = { 10, 10 }
Open({ { link = "cloth", count = 3 } })
check(#taken == 1, "two half stacks have room, though they add up to a full one")
free = 2
Open({ { link = "sword", count = 1 }, { link = "axe", count = 1 } })
check(#taken == 2 and #printed == 0, "room for both, both are taken, nothing is said")
free, herbFree = 1, 1
Open({ { link = "sword", count = 1 }, { link = "herb", count = 1 } })
check(#taken == 2 and #printed == 0, "a herb counts against the herb bag and leaves the last normal slot")
free, herbFree = 1, 0
Open({ { link = "herb", count = 1 } })
check(#taken == 1, "with the herb bag full it takes a normal slot")
free, herbFree = 0, 1
Open({ { link = "sword", count = 1 } })
check(#taken == 0, "a sword never counts on the herb bag")

-- ---------------------------------------------------------------------------
-- LootSparkle
-- ---------------------------------------------------------------------------
local cvar = "0"
env.GetCVar = function()
	return cvar
end
env.SetCVar = function(_, value)
	cvar = value
end
env.C_AddOns = {
	IsAddOnLoaded = function()
		return false
	end,
}
sandbox:load("Modules/QoL/LootSparkle.lua")
C.QoL.LootSparkle = true
QoL:UpdateLootSparkle()
check(cvar == "1", "the sparkle goes on")
combat = true
C.QoL.LootSparkle = false
QoL:UpdateLootSparkle()
check(cvar == "1" and deferred.LootSparkle and K.DB.lootSparkleRestore == "0", "turned off in a fight, the setting waits")
combat = false
deferred.LootSparkle()
check(cvar == "0" and K.DB.lootSparkleRestore == nil, "and goes back after it")
check(#sandbox.errors == 0, "no errors")
