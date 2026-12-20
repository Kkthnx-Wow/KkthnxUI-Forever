-- Automation and map fixes: what a quest reward choice takes, when a summon is
-- confirmed, and names typed in lower case outside plain English letters.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.Print = function() end
K.HidesWhisper = function()
	return false
end
sandbox:load("Modules/Automation/Core.lua")
local Auto = sandbox:module("Automation")

-- ---------------------------------------------------------------------------
-- Summons
-- ---------------------------------------------------------------------------
local popup, canPort, confirmed = true, true, 0
local recovery, risen, joined = 0, 0, 0
env.GetCorpseRecoveryDelay = function()
	return recovery
end
env.AcceptResurrect = function()
	risen = risen + 1
end
env.AcceptGroup = function()
	joined = joined + 1
end
env.IsInGroup = function()
	return false
end
env.C_InstanceEncounter = { IsEncounterInProgress = function()
	return false
end }
env.StaticPopup_FindVisible = function() end
K.IsKnownPlayer = function()
	return true
end
env.InCombatLockdown = function()
	return false
end
-- Blizzard's own pair covers all three summon popups.
env.IsSummonConfirmationDialogVisible = function()
	return popup
end
env.HideSummonConfirmationDialogs = function()
	popup = false
end
env.StaticPopup_Hide = function() end
env.PlayerCanTeleport = function()
	return canPort
end
env.C_SummonInfo = {
	GetSummonConfirmSummoner = function()
		return "Bob"
	end,
	GetSummonConfirmAreaName = function()
		return "Place"
	end,
	ConfirmSummon = function()
		confirmed = confirmed + 1
	end,
}
C.Automation.AutoSummon = true
sandbox:load("Modules/Automation/AutoAccept.lua")
Auto:SetupAutoAccept()
local function Summon(change)
	C.Automation.AutoSummon, popup, canPort = true, true, true
	sandbox:fire("CONFIRM_SUMMON")
	if change then
		change()
	end
	local before = confirmed
	sandbox:runTimers()
	return confirmed > before
end
check(Summon(), "a summon is confirmed after the wait")
check(not popup, "and its popup goes")
popup = true
sandbox:fire("CONFIRM_SUMMON")
sandbox:fire("CANCEL_SUMMON")
confirmed = 0
sandbox:runTimers()
check(confirmed == 0, "a cancelled summon drops its wait")
sandbox:fire("CONFIRM_SUMMON")
sandbox:fire("CONFIRM_SUMMON")
sandbox:runTimers()
check(confirmed == 1, "a second summon replaces the wait of the first")
check(not Summon(function()
	popup = false
end), "not when you closed the popup")
check(not Summon(function()
	C.Automation.AutoSummon = false
end), "not when the option went off meanwhile")
check(not Summon(function()
	canPort = false
end), "not when you cannot teleport")

-- Resurrections
C.Automation.AutoResurrect = true
recovery = 60
sandbox:fire("RESURRECT_REQUEST", "Bob")
check(risen == 0, "a resurrection waits for you while the game still holds its button back")
recovery = 0
sandbox:fire("RESURRECT_REQUEST", "Bob")
check(risen == 1, "and is taken without that delay")

-- Invites
C.Automation.AutoInvite = true
env.QueueStatusButton = nil
sandbox:fire("PARTY_INVITE_REQUEST", "Bob", true, false, false, false, false, "bob")
sandbox:runTimers()
check(joined == 0, "an invite that asks for a role is left to you")
sandbox:fire("PARTY_INVITE_REQUEST", "Bob", false, false, false, false, false, "bob")
sandbox:runTimers()
check(joined == 1, "a plain one is accepted")

-- ---------------------------------------------------------------------------
-- Whisper invite
-- ---------------------------------------------------------------------------
local invited
env.C_PartyInfo = {
	InviteUnit = function(name)
		invited = name
	end,
}
env.IsInGroup = function()
	return false
end
C.Automation.WhisperInvite, C.Automation.WhisperInviteWord = true, "инв"
sandbox:load("Modules/Automation/WhisperInvite.lua")
Auto:SetupWhisperInvite()
sandbox:fire("CHAT_MSG_WHISPER", "Инв", "Bob")
check(invited == "Bob", "the keyword matches in any case in Cyrillic too")

-- ---------------------------------------------------------------------------
-- Duel to the death
-- ---------------------------------------------------------------------------
local cancelled = 0
env.CancelDuel = function()
	cancelled = cancelled + 1
end
C.Automation.DeclineDuels = true
K.IsKnownPlayer = function()
	return false
end
sandbox:load("Modules/Automation/DeclineDuel.lua")
Auto:SetupDeclineDuel()
sandbox:fire("DUEL_TO_THE_DEATH_REQUESTED", "Bob")
check(cancelled == 1, "a duel to the death is declined like any other")

-- ---------------------------------------------------------------------------
-- Quest rewards
-- ---------------------------------------------------------------------------
local items = {
	-- equip slot, class, subclass, item level, price, usable
	[1] = { "INVTYPE_SHOULDER", 4, 1, 20, 100, true },
	[2] = { "INVTYPE_SHOULDER", 4, 3, 20, 300, true },
	[3] = { "INVTYPE_WEAPON", 2, 4, 20, 100, true },
	[4] = { "INVTYPE_CHEST", 4, 1, 40, 90, true },
	[5] = { "INVTYPE_CHEST", 4, 3, 25, 100, false },
	[6] = { "INVTYPE_CHEST", 4, 1, 25, 102, false },
	[10] = { "INVTYPE_WEAPON", 2, 4, 30, 0, true },
	[11] = { "INVTYPE_CHEST", 4, 1, 20, 0, true },
	[12] = { "INVTYPE_TRINKET", 4, 0, 20, 100, true },
	[13] = { "INVTYPE_TRINKET", 4, 0, 20, 300, true },
}
local choices, worn, took, left, dual = {}, {}, nil, false, false
env.Enum = { ItemClass = { Weapon = 2, Armor = 4 } }
env.Pawn = false
env.UnitLevel = function()
	return 20
end
env.CanDualWield = function()
	return dual
end
env.ItemLocation = {
	CreateFromEquipmentSlot = function(_, slot)
		return slot
	end,
}
env.C_Item = {
	GetItemInfo = function(id)
		return 1, 1, 1, 1, items[id][6] and 1 or 30, 1, 1, 1, 1, 1, items[id][5]
	end,
	GetItemInfoInstant = function(id)
		local item = items[id]
		return id, "", "", item[1], 0, item[2], item[3]
	end,
	GetDetailedItemLevelInfo = function(id)
		return items[id][4]
	end,
	DoesItemExist = function(slot)
		return worn[slot] ~= nil
	end,
	GetItemLink = function(slot)
		return worn[slot]
	end,
	GetCurrentItemLevel = function(slot)
		return items[worn[slot]][4]
	end,
}
env.GetQuestID = function()
	return 7
end
env.GetNumQuestChoices = function()
	return #choices
end
env.GetNumQuestRewards = function()
	return 0
end
env.GetQuestMoneyToGet = function()
	return 0
end
env.GetQuestItemInfo = function(_, i)
	return "", "", 1, 2, items[choices[i]][6], choices[i]
end
env.GetQuestItemLink = function(_, i)
	return choices[i]
end
env.GetQuestReward = function(i)
	took = i
end
local yes = function()
	return true
end
Auto.CanAutomate, Auto.ShouldTurnIn, Auto.TryAction = yes, yes, yes
Auto.HoldQuest = function() end
Auto.LeaveToPlayer = function()
	left = true
end
Auto.FreeBagSlots = function()
	return 5
end
C.AutoQuest.TurnIn, C.AutoQuest.RewardMode = true, "TAKE"
sandbox:load("Modules/Automation/TurnIn.lua")
local function Choose(list, equipped, upgrades, canDual)
	choices, worn, took, left, dual = list, equipped, nil, false, canDual or false
	C.AutoQuest.PreferUpgrades = upgrades
	Auto:OnQuestComplete()
	return took
end
check(Choose({ 3, 4 }, { [16] = 10, [5] = 11 }, true) == 2, "without dual wield, an empty off hand does not make a worse weapon an upgrade")
check(Choose({ 1, 2 }, {}, true) == nil and left, "two upgrades as good as each other are left to you")
check(Choose({ 5, 6 }, { [5] = 11 }, false) == nil and left, "gear for a later level is yours to pick, not sold for its price")
check(Choose({ 12, 13 }, {}, false) == nil and left, "two trinkets are yours to pick, not sold for their price")
check(Choose({ 12, 13 }, {}, true) == nil and left, "also with upgrades preferred")
check(Choose({ 1, 12 }, {}, true) == nil and left, "nor is an upgrade taken over a trinket")
check(#sandbox.errors == 0, "no errors")
