-- Under master loot the stock loot window gets its events back, since its
-- assign menu reads the slot from that window. Any other time ours has them.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})
C = env.KkthnxUI[2]
C.Loot.Enable = true

local grouped, method = true, 3
env.Enum.LootMethod = { Masterlooter = 2, Group = 3 }
env.Enum.ItemQuality = { Poor = 0, Common = 1 }
env.IsInGroup = function()
	return grouped
end
env.C_PartyInfo = {
	GetLootMethod = function()
		return method
	end,
}
env.GetNumLootItems = function()
	return 0
end
env.IsFishingLoot = function()
	return false
end
env.UnitExists = function()
	return false
end
env.CloseLoot = function() end
env.StaticPopup_Hide = function() end
env.UISpecialFrames = {}
env.GetCursorPosition = function()
	return 0, 0
end

local events = { LOOT_OPENED = true, LOOT_CLOSED = true }
local shown = false
env.LootFrame = {
	UnregisterAllEvents = function()
		events = {}
	end,
	RegisterEvent = function(_, event)
		events[event] = true
	end,
	UnregisterEvent = function(_, event)
		events[event] = nil
	end,
	IsShown = function()
		return shown
	end,
}
K.CreateMover = function() end
K.SetBorderColor = function() end
K.IsGamepadUI = function()
	return false
end

sandbox:load("Modules/Misc/Loot.lua")
local Loot = K:GetModule("Loot")
Loot:OnEnable()
local frame = env.KKUI_LootFrame
frame.KKUI_Mover = false
check(next(events) == nil, "the stock window starts without events")

Loot.UpdateLootOwner()
check(next(events) == nil, "group loot keeps our window")
Loot:LOOT_OPENED(nil, false)
check(frame:IsShown(), "ours opens under group loot")

method = 2
Loot.UpdateLootOwner()
check(events.LOOT_OPENED and events.LOOT_CLOSED, "master loot hands the events to the stock window")
check(not frame:IsShown(), "ours closes if it was open at the switch")
Loot:LOOT_CLOSED()
Loot:LOOT_OPENED(nil, false)
check(not frame:IsShown(), "ours stays closed under master loot")

method = 3
Loot.UpdateLootOwner()
Loot:LOOT_OPENED(nil, false)
check(events.LOOT_OPENED and not frame:IsShown(), "the stock window stays for the rest of the group")

shown = true
grouped = false
Loot.UpdateLootOwner()
check(events.LOOT_OPENED and events.LOOT_CLOSED, "an open stock window keeps its events until it hides")
shown = false
Loot.UpdateLootOwner()
check(next(events) == nil, "then gives them back")
Loot:LOOT_OPENED(nil, false)
check(frame:IsShown(), "and ours opens again")
