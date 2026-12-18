-- QoL review fixes, part two: the kept "not eligible to kick" error goes
-- through the shared pattern builder, the durability warning follows a new
-- threshold at once, and the fishing bar does nothing while no pole is in hand.

local env = sandbox.env

-- ---------------------------------------------------------------------------
-- Fakes
-- ---------------------------------------------------------------------------

env.Enum = {
	ItemClass = { Weapon = 2 },
	ItemWeaponSubclass = { Fishingpole = 20 },
	SpellBookSpellBank = { Player = 0 },
}

-- The error frame.
local shownErrors = {}
env.UIErrorsFrame = env.CreateFrame("Frame", "UIErrorsFrame")
env.UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
env.UIErrorsFrame.AddMessage = function(_, message)
	shownErrors[#shownErrors + 1] = message
end
env.UIErrorsFrame.TryDisplayMessage = function(_, _, message)
	shownErrors[#shownErrors + 1] = message
end
env.ERR_PARTY_LFG_BOOT_NOT_ELIGIBLE_S = "%s is not eligible to be kicked (yet)."

-- Gear wear: slot -> { current, maximum }.
local wear = {}
env.INVSLOT_FIRST_EQUIPPED, env.INVSLOT_LAST_EQUIPPED = 1, 19
env.GetInventoryItemDurability = function(slot)
	local w = wear[slot]
	if w then
		return w[1], w[2]
	end
end

-- Fishing: what is in the main hand, the bags and how often they are read.
local fishing = { mainHand = nil, bags = {}, countReads = 0 }
env.GetInventoryItemID = function(_, slot)
	return slot == 16 and fishing.mainHand or nil
end
env.GetProfessions = function()
	return nil, nil, nil, 4
end
env.GetProfessionInfo = function()
	return "Fishing", nil, 100, 300, 1, 0
end
env.C_SpellBook = {
	GetSpellBookItemInfo = function()
		return { spellID = 7620, name = "Fishing", isPassive = false }
	end,
}
env.C_Spell = {
	GetSpellInfo = function()
		return { iconID = 136245 }
	end,
}
env.C_Item = {
	GetItemCount = function(id)
		fishing.countReads = fishing.countReads + 1
		return fishing.bags[id] or 0
	end,
	IsUsableItem = function()
		return true
	end,
	GetItemIconByID = function(id)
		return id
	end,
	GetItemSubClassInfo = function()
		return "Fishing Poles"
	end,
	GetItemInfoInstant = function(id)
		if id == 6256 then
			return id, nil, nil, nil, nil, 2, 20
		end
		return id, nil, nil, nil, nil, 2, 7
	end,
}
env.C_PaperDollInfo = {
	GetTemporaryEnchantmentInfo = function()
		return nil
	end,
}
env.RegisterStateDriver = function() end
env.InCombatLockdown = function()
	return false
end

local K, C = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/HideErrors.lua")
sandbox:load("Modules/QoL/Durability.lua")
sandbox:load("Modules/QoL/FishingBar.lua")
local QoL = sandbox:module("QoL")

-- ---------------------------------------------------------------------------
-- Hide errors
-- ---------------------------------------------------------------------------

QoL:SetupHideErrors()
sandbox:fire("UI_ERROR_MESSAGE", 1, "Bob is not eligible to be kicked (yet).")
check(shownErrors[1] == "Bob is not eligible to be kicked (yet).", "the not eligible line, pattern characters included, is kept")
sandbox:fire("UI_ERROR_MESSAGE", 2, "Not enough rage")
check(#shownErrors == 1, "other errors stay hidden")

-- A translation that reorders its arguments is left alone rather than guessed at.
env.ERR_PARTY_LFG_BOOT_NOT_ELIGIBLE_S = "%1$s is not eligible"
QoL:SetupHideErrors()
sandbox:fire("UI_ERROR_MESSAGE", 1, "Bob is not eligible")
check(#shownErrors == 1, "a reordered format string keeps nothing")

-- ---------------------------------------------------------------------------
-- Durability: the threshold slider applies at once
-- ---------------------------------------------------------------------------

check(type(QoL.RefreshDurability) == "function", "the threshold has a live refresh")
C.QoL.LowDurability = true
C.QoL.DurabilityThreshold = 25
wear[1] = { 50, 100 }
QoL:SetupDurability()
local alert = QoL.alerts and QoL.alerts.DurabilityAlert
check(alert and not alert.frame:IsShown(), "gear at 50% does not warn under a 25% threshold")
C.QoL.DurabilityThreshold = 60
QoL:RefreshDurability()
check(alert and alert.frame:IsShown(), "raising the threshold above the worst piece warns at once")
C.QoL.DurabilityThreshold = 25
QoL:RefreshDurability()
check(alert and not alert.frame:IsShown(), "lowering it again drops the warning at once")
C.QoL.LowDurability = false
C.QoL.DurabilityThreshold = 60
QoL:RefreshDurability()
check(alert and not alert.frame:IsShown(), "with the warning off the slider changes nothing")

-- ---------------------------------------------------------------------------
-- Fishing bar: idle without a pole
-- ---------------------------------------------------------------------------

C.QoL.FishingBar = true
fishing.bags[6530] = 3 -- Nightcrawlers
QoL:SetupFishingBar()
local fishButton, lureButton = env.KKUI_FishingButton, env.KKUI_FishingLureButton
check(fishButton ~= nil and lureButton ~= nil, "the fishing buttons are built")

fishing.countReads = 0
sandbox:fire("BAG_UPDATE_DELAYED")
check(fishing.countReads == 0, "with no pole a bag change reads nothing, got " .. fishing.countReads)

if fishButton and lureButton then
	local writes = 0
	local function counting(self, key, value)
		writes = writes + 1
		self.__attr = self.__attr or {}
		self.__attr[key] = value
	end
	fishButton.SetAttribute = counting
	lureButton.SetAttribute = counting

	fishing.mainHand = 6256 -- a fishing pole
	sandbox:fire("UNIT_INVENTORY_CHANGED", "player")
	check(fishButton.__attr and fishButton.__attr.spell == 7620, "equipping a pole sets the Fishing spell")
	check(lureButton.__attr and lureButton.__attr.macrotext1 == "/use item:6530\n/use 16", "and the lure macro")

	writes = 0
	sandbox:fire("BAG_UPDATE_DELAYED")
	check(writes == 0, "a bag change with the same lure writes no attribute, got " .. writes)

	fishing.bags[6529] = 1 -- a Shiny Bauble does not beat Nightcrawlers
	fishing.bags[6532] = 1 -- Bright Baubles do
	sandbox:fire("BAG_UPDATE_DELAYED")
	check(lureButton.__attr.macrotext1 == "/use item:6532\n/use 16", "a better lure in the bags is picked up")
end

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
