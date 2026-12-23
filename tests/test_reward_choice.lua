-- Quest rewards that are the player's call (Automation/TurnIn.lua), and the
-- junk marks as the options' list editor reads and writes them (Bags/Assign.lua).

local env = sandbox.env
local WEAPON, ARMOR, CONTAINER = 2, 4, 1
local ITEMS = {
	[1] = { price = 100, class = WEAPON, sub = 4, loc = "INVTYPE_WEAPON", level = 10 }, -- mace
	[2] = { price = 50, class = 0, sub = 0, loc = "" }, -- potion
	[3] = { price = 80, class = CONTAINER, sub = 0, loc = "INVTYPE_BAG" },
	[4] = { price = 80, class = CONTAINER, sub = 0, loc = "INVTYPE_BAG" },
	[5] = { price = 90, class = WEAPON, sub = 10, loc = "INVTYPE_2HWEAPON", level = 10 }, -- staff, never a rogue's
	[6] = { price = 10, class = ARMOR, sub = 2, loc = "INVTYPE_CHEST", level = 30, usable = true },
	[7] = { price = 10, class = ARMOR, sub = 2, loc = "INVTYPE_HEAD", level = 40, usable = true },
}
local offered, taken = {}, nil
local function Id(link)
	return tonumber(link) or tonumber(tostring(link):match("%d+"))
end
env.UnitLevel = function()
	return 20
end
env.GetQuestID = function()
	return 100
end
env.GetNumQuestChoices = function()
	return #offered
end
env.GetNumQuestRewards = function()
	return 0
end
env.GetQuestItemInfo = function(_, index)
	local id = offered[index]
	return "x", 1, 1, 1, ITEMS[id].usable or false, id
end
env.GetQuestItemLink = function(_, index)
	return "item:" .. offered[index]
end
env.GetQuestReward = function(choice)
	taken = choice
end
env.C_Item.GetItemInfo = function(item)
	local data = ITEMS[Id(item)]
	return "x", nil, 1, 10, 1, nil, nil, 1, data.loc, 1, data.price, data.class, data.sub
end
env.C_Item.GetItemInfoInstant = function(item)
	local data = ITEMS[Id(item)]
	return Id(item), "", "", data.loc, 1, data.class, data.sub
end
env.C_Item.GetDetailedItemLevelInfo = function(item)
	return ITEMS[Id(item)].level
end
env.C_Item.DoesItemExist = function()
	return true
end
env.C_Item.GetItemLink = function()
	return "item:6"
end
env.C_Item.GetCurrentItemLevel = function()
	return 5
end
env.ItemLocation = {
	CreateFromEquipmentSlot = function()
		return {}
	end,
}
env.PawnShouldItemLinkHaveUpgradeArrowUnbudgeted = false
env.CanDualWield = function()
	return true
end

for _, name in ipairs({ "ERR_INV_FULL", "ERR_BAG_FULL", "ERR_ITEM_MAX_COUNT", "ERR_QUEST_FAILED_BAG_FULL_S", "ERR_QUEST_FAILED_MAX_COUNT_S", "ERR_QUEST_FAILED_NOT_ENOUGH_MONEY", "ERR_QUEST_FAILED_MISSING_ITEMS", "ERR_QUEST_LOG_FULL", "ERR_QUEST_FAILED_S", "ERR_QUEST_FAILED_LOW_LEVEL", "ERR_QUEST_FAILED_TOO_MANY_DAILY_QUESTS_I" }) do
	env[name] = name .. " %s"
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
K.Class = "ROGUE"
env.Enum.ItemClass = { Weapon = WEAPON, Armor = ARMOR, Container = CONTAINER }
env.LibStub = { libs = {}, minors = {}, minor = 0 }
sandbox:load("Libraries/LibStub/LibStub.lua")
env.Enum.ItemArmorSubclass = { Leather = 2, Mail = 3, Plate = 4, Shield = 6, Libram = 7, Idol = 8, Totem = 9, Sigil = 10 }
env.Enum.ItemWeaponSubclass = {
	Axe1H = 0,
	Axe2H = 1,
	Bows = 2,
	Guns = 3,
	Mace1H = 4,
	Mace2H = 5,
	Polearm = 6,
	Sword1H = 7,
	Sword2H = 8,
	Warglaive = 9,
	Staff = 10,
	Unarmed = 13,
	Dagger = 15,
	Thrown = 16,
	Crossbow = 18,
	Wand = 19,
}
sandbox:load("Libraries/LibUnfitKit-1.0/LibUnfitKit-1.0.lua")
if not K.GearSlotsFor then
	sandbox:load("Core/API.lua")
end
sandbox:load("Modules/Automation/Core.lua")
sandbox:load("Modules/Automation/Quest.lua")
sandbox:load("Modules/Automation/TurnIn.lua")
local Auto = sandbox:module("Automation")
Auto.CanAutomate = function()
	return true
end
Auto.ShouldTurnIn = function()
	return true
end
Auto.FreeBagSlots = function()
	return 5
end
Auto.TryAction = function()
	return true
end
C.AutoQuest.RewardMode = "TAKE"
C.AutoQuest.PreferUpgrades = false

local function Offer(...)
	offered, taken = { ... }, nil
	Auto:OnQuestComplete()
	return taken
end
check(Offer(2, 3) == 2, "the dearest of plain rewards is still taken, got " .. tostring(taken))
check(Offer(1, 2) == nil, "a mace a rogue could still train is left to the player")
check(Offer(5, 2) == 1, "a staff no rogue can use is taken for its price")
check(Offer(3, 4) == nil, "two rewards worth the same are left to the player")
check(Offer(2, 3, 4) == nil, "also when a cheaper one comes first")
C.AutoQuest.PreferUpgrades = true
check(Offer(6, 2) == 1, "the only upgrade is taken")
check(Offer(6, 7) == nil, "one of two upgrades is not, even when it is the bigger one")

-- Junk marks in the options

K:NewModule("Bags").UpdateAll = function() end
sandbox:load("Modules/Bags/Assign.lua")
K:SetConfig({ "Bags", "JunkList", 30 }, true)
K:SetConfig({ "Bags", "JunkList", 7 }, true)
check(K.GetJunkText() == "7, 30", "the marks read as a sorted line, got " .. K.GetJunkText())
K.SetJunkText("30, 2511")
check(K.GetJunkText() == "30, 2511", "a line written back drops and adds marks")
check(C.Bags.JunkList[7] == nil and K.ActiveProfile.Bags.JunkList[2511] == true, "in the live settings and the profile")
K.SetJunkText("")
check(K.GetJunkText() == "", "an empty line clears them")
check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
