-- Options switched off, or on, in the middle of what they do: a repair waiting
-- for gold, a reward page waiting for item data, a marked reward, a junk sale
-- under way, and the rare card's secure button in a fight.
local env = sandbox.env
local combat = false
env.InCombatLockdown = function()
	return combat
end

-- A merchant, a bill of 100 and no money.
local money, repairs = 0, 0
env.CanMerchantRepair = function()
	return true
end
env.GetRepairAllCost = function()
	return 100, true
end
env.GetMoney = function()
	return money
end
env.IsInGuild = function()
	return false
end
env.IsShiftKeyDown = function()
	return false
end
env.IsControlKeyDown = env.IsShiftKeyDown
env.IsAltKeyDown = env.IsShiftKeyDown
env.RepairAllItems = function()
	repairs = repairs + 1
end

-- A reward page for quest 50 with two choices, the second one cold.
local cached, taken = false, 0
env.GetQuestID = function()
	return 50
end
env.GetNumQuestChoices = function()
	return 2
end
env.GetNumQuestRewards = function()
	return 0
end
env.GetQuestMoneyToGet = function()
	return 0
end
env.GetQuestItemInfo = function(_, index)
	return "Item", 1, 1, 1, true, index
end
env.GetQuestReward = function()
	taken = taken + 1
end
env.C_Item = env.C_Item or {}
env.C_Item.GetItemInfo = function(id)
	if id == 2 and not cached then
		return nil
	end
	return "Item", nil, 1, 1, 1, "", "", 1, "", 1, id * 10
end
env.C_Item.IsEquippableItem = function()
	return false
end
env.C_QuestLog = {
	IsWorldQuest = function()
		return false
	end,
	IsRepeatableQuest = function()
		return false
	end,
	IsOnQuest = function()
		return true
	end,
	GetTitleForQuestID = function()
		return "Quest"
	end,
}

for _, name in ipairs({ "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_ITEM_MAX_COUNT", "ERR_QUEST_FAILED_BAG_FULL_S", "ERR_QUEST_FAILED_MAX_COUNT_S", "ERR_QUEST_FAILED_NOT_ENOUGH_MONEY", "ERR_QUEST_FAILED_MISSING_ITEMS", "ERR_QUEST_LOG_FULL", "ERR_QUEST_FAILED_S", "ERR_QUEST_FAILED_LOW_LEVEL", "ERR_QUEST_FAILED_TOO_MANY_DAILY_QUESTS_I" }) do
	env[name] = name .. " %s"
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.Print = function() end
sandbox:load("Modules/Automation/Core.lua")
for _, file in ipairs({ "AutoRepair", "SellJunk", "AutoAccept", "Quest", "TurnIn" }) do
	sandbox:load("Modules/Automation/" .. file .. ".lua")
end
local Auto = sandbox:module("Automation")

-- ---------------------------------------------------------------------------
-- A repair waiting for gold
-- ---------------------------------------------------------------------------
C.Automation.Enable, C.Automation.AutoRepair, C.Automation.SellJunk, C.Automation.Restock = true, true, false, false
Auto:ApplyAutomation()
sandbox:fire("MERCHANT_SHOW")
check(repairs == 0, "too poor, so it waits")
money = 500
sandbox:fire("PLAYER_MONEY")
check(repairs == 1, "and repairs once there is gold, got " .. repairs)
sandbox:fire("MERCHANT_CLOSED")

money, repairs = 0, 0
sandbox:fire("MERCHANT_SHOW")
C.Automation.Enable = false
Auto:ApplyAutomation()
money = 500
sandbox:fire("PLAYER_MONEY")
check(repairs == 0, "switched off while waiting, it never spends the gold")

-- ---------------------------------------------------------------------------
-- A reward page
-- ---------------------------------------------------------------------------
C.AutoQuest.Enable, C.AutoQuest.TurnIn, C.AutoQuest.RewardMode, C.AutoQuest.PreferUpgrades = true, true, "TAKE", false
Auto.FreeBagSlots = function()
	return 10
end
local loaded
Auto.WaitForItemData = function(_, _, callback)
	loaded = callback
end
env.QuestFrame = env.CreateFrame("Frame")
env.QuestFrame:Show()

Auto:SetupQuests()
sandbox:runTimers()
sandbox:fire("QUEST_COMPLETE")
check(loaded ~= nil and taken == 0, "a cold reward item is waited for")
cached = true
loaded()
check(taken == 1, "and the reward is taken once it is known, got " .. taken)

cached, taken, loaded = false, 0, nil
sandbox:fire("QUEST_FINISHED")
sandbox:fire("QUEST_TURNED_IN", 50)
sandbox:fire("QUEST_COMPLETE")
check(loaded ~= nil, "it waits again")
C.AutoQuest.Enable = false
Auto:SetupQuests()
cached = true
if loaded then
	loaded()
end
check(taken == 0, "switched off while waiting, no reward is taken")

-- The marker goes too.
local made = {}
local realCreate = env.CreateFrame
env.CreateFrame = function(...)
	local frame = realCreate(...)
	made[#made + 1] = frame
	rawset(frame, "NineSlice", false) -- no border art of the game's own
	return frame
end
local reward = sandbox:newFrame("Button")
reward.type = "choice"
rawset(reward, "GetID", function()
	return 2
end)
rawset(reward, "GetFrameLevel", function()
	return 1
end)
reward:Show()
env.QuestInfoRewardsFrame = { RewardButtons = { reward } }
C.AutoQuest.Enable, C.AutoQuest.RewardMode = true, "HIGHLIGHT"
Auto:SetupQuests()
sandbox:runTimers()
sandbox:load("Modules/Automation/TurnIn.lua")
Auto:OnQuestComplete()
local marker
for _, frame in ipairs(made) do
	if frame:GetParent() == reward then
		marker = frame
	end
end
check(marker and marker:IsShown(), "the best seller is marked")
C.AutoQuest.Enable = false
Auto:SetupQuests()
check(marker and not marker:IsShown() and marker:GetParent() == nil, "switched off, the marker leaves the button")

-- ---------------------------------------------------------------------------
-- The rare card, first switched on in a fight
-- ---------------------------------------------------------------------------
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/RareCard.lua")
sandbox:load("Modules/QoL/RareAlert.lua")
local QoL = sandbox:module("QoL")
QoL.enabled = true
combat = true
C.QoL.RareAlert = true
QoL:ApplyFeature("RareAlert")
check(QoL:IsFeatureRunning("RareAlert"), "Rare Alert starts in a fight")
check(rawget(env, "KKUI_RareCardTarget") == nil, "but its secure button is not built there")
sandbox:fire("PLAYER_REGEN_DISABLED")
combat = false
sandbox:fire("PLAYER_REGEN_ENABLED")
check(rawget(env, "KKUI_RareCardTarget") ~= nil, "it is built when the fight ends")
C.QoL.RareAlert = false
QoL:ApplyFeature("RareAlert")
check(not QoL:IsFeatureRunning("RareAlert"), "and Rare Alert stops again")

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
