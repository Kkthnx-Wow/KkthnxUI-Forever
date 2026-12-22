-- Auto Confirm Bind on Pickup Solo: the item is confirmed and its question is
-- gone in the same frame. In a group, or with the option off, the game asks.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

local grouped, confirmed, popup = false, {}, nil
env.IsInGroup = function()
	return grouped
end
env.ConfirmLootSlot = function(slot)
	confirmed[#confirmed + 1] = slot
end
-- Like the game's: without data any question of that kind goes, with data only its own.
env.StaticPopup_Hide = function(which, data)
	if which == "LOOT_BIND" and popup and (not data or data == popup) then
		popup = nil
	end
end
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/FastLoot.lua")
local QoL = sandbox:module("QoL")
QoL.enabled = true
C.QoL.ConfirmBoPSolo = true
QoL:ApplyFeature("ConfirmBoPSolo")
check(QoL:IsFeatureRunning("ConfirmBoPSolo"), "switched on, it starts without a reload")

-- The game registers first, so its question is already up when ours runs.
local function Ask(slot)
	popup = slot
	sandbox:fire("LOOT_BIND_CONFIRM", slot)
end

Ask(2)
check(#confirmed == 1 and confirmed[1] == 2, "solo, the asked slot is confirmed once")
check(popup == nil, "and the question is gone in the same frame")

-- The other order: the question opens after ours ran.
sandbox:fire("LOOT_BIND_CONFIRM", 3)
popup = 3
sandbox:runTimers()
check(popup == nil, "a question that opens later in the frame goes too")

-- One frame, two items: the first one's cleanup leaves a question it did not answer.
sandbox:fire("LOOT_BIND_CONFIRM", 1)
grouped = true
Ask(4)
sandbox:runTimers()
check(popup == 4, "the question for another slot stays")

confirmed = {}
Ask(1)
sandbox:runTimers()
check(#confirmed == 0 and popup == 1, "in a group nothing is confirmed and the game asks")

grouped = false
C.QoL.ConfirmBoPSolo = false
QoL:ApplyFeature("ConfirmBoPSolo")
check(not QoL:IsFeatureRunning("ConfirmBoPSolo"), "switched off, it stops without a reload")
Ask(1)
sandbox:runTimers()
check(#confirmed == 0 and popup == 1, "switched off, the game asks")
C.QoL.ConfirmBoPSolo = true
QoL:ApplyFeature("ConfirmBoPSolo")
Ask(5)
check(#confirmed == 1 and confirmed[1] == 5 and popup == nil, "switched on again, one item is confirmed once")
check(#sandbox.errors == 0, "no errors")
