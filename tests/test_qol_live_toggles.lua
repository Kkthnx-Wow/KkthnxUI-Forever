-- QoL features that switch on and off without a reload: Hide Tutorials, Quest
-- Levels and Flight Times. Off must leave nothing running, on again must work
-- without stacking a second hook.

local env = sandbox.env

-- Hide Tutorials
local cvars = {}
env.SetCVar = function(name, value)
	cvars[name] = value
end
env.SetCVarBitfield = function() end
env.HelpTip = {
	Show = function() end,
	framePool = {
		EnumerateActive = function()
			return function() end
		end,
	},
}

-- Quest Levels
env.C_QuestLog = {
	GetQuestDifficultyLevel = function()
		return 12
	end,
	IsEliteQuest = function()
		return false
	end,
	GetSelectedQuest = function()
		return 5
	end,
}
env.GetQuestID = function()
	return 5
end
env.QuestFrameGreetingPanel_OnShow = function() end
env.QuestInfo_Display = function() end
local updated = 0
env.GossipAvailableQuestButtonMixin = {
	UpdateTitleForQuest = function()
		updated = updated + 1
	end,
	Setup = function(self)
		self:UpdateTitleForQuest()
	end,
}

-- Flight Times: one flight master at A with a direct route to B.
local onTaxi = false
env.TakeTaxiNode = function() end
env.TaxiRequestEarlyLanding = function() end
env.TaxiNodeOnButtonEnter = function() end
env.NumTaxiNodes = function()
	return 2
end
env.TaxiNodeName = function(slot)
	return slot == 1 and "A" or "B"
end
env.TaxiNodeGetType = function(slot)
	return slot == 1 and "CURRENT" or "REACHABLE"
end
env.GetNumRoutes = function()
	return 1
end
env.TaxiGetNodeSlot = function(slot)
	return slot
end
env.UnitOnTaxi = function()
	return onTaxi
end
env.GetTaxiMapID = function() end
local tooltipLines = 0
env.GameTooltip = {
	AddDoubleLine = function()
		tooltipLines = tooltipLines + 1
	end,
	Show = function() end,
}
env.FlightMap_FlightPointPinMixin = { OnMouseEnter = function() end }
-- The flight map with one pin made before the mixin was hooked, as on a visit
-- with the option off: its OnEnter script holds the plain method for good.
local oldPin = env.CreateFrame("Frame")
oldPin.taxiNodeData = { slotIndex = 2 }
oldPin:SetScript("OnEnter", env.FlightMap_FlightPointPinMixin.OnMouseEnter)
env.FlightMapFrame = env.CreateFrame("Frame")
env.FlightMapFrame.EnumeratePinsByTemplate = function()
	local done = false
	return function()
		if not done then
			done = true
			return oldPin
		end
	end
end

local K = sandbox:loadCore()
sandbox:setupConfig({})
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/HideTips.lua")
sandbox:load("Modules/QoL/QuestLevels.lua")
sandbox:load("Modules/QoL/FlightTimes.lua")
local Module = sandbox:module("QoL")
local C = env.KkthnxUI[2]
Module.enabled = true

local function set(key, value)
	C.QoL[key] = value
	Module:ApplyFeature(key)
end

-- Hide Tutorials

-- One tip on screen, as Blizzard's pool hands it out.
local tip = sandbox:newFrame("Frame")
local function ShowTip()
	tip:Show()
	env.HelpTip:Show()
end
env.HelpTip.framePool.EnumerateActive = function()
	local done = not tip:IsShown()
	return function()
		if not done then
			done = true
			return tip
		end
	end
end

set("HideTips", true)
check(Module:IsFeatureRunning("HideTips"), "Hide Tutorials starts live")
check(cvars.showTutorials == "0", "tutorials are switched off")
local showTip = env.HelpTip.Show
ShowTip()
sandbox:runTimers()
check(not tip:IsShown(), "a tip that pops up is closed")

set("HideTips", false)
ShowTip()
sandbox:runTimers()
check(tip:IsShown(), "off, a tip stays")

-- A pass queued right before the switch is dropped.
set("HideTips", true)
ShowTip()
set("HideTips", false)
sandbox:runTimers()
check(tip:IsShown(), "a pending pass does not run after the switch off")

set("HideTips", true)
check(env.HelpTip.Show == showTip, "switching on again does not hook a second time")
set("HideTips", false)

-- Quest Levels

local header = sandbox:newFrame("FontString", "QuestInfoTitleHeader")
sandbox:newFrame("Frame", "QuestInfoFrame")
sandbox:newFrame("Frame", "QuestFrameGreetingPanel")

set("QuestLevels", true)
header:SetText("Title")
env.QuestInfo_Display()
check(header:GetText() == "[12] Title", "the quest text title gets its level: " .. tostring(header:GetText()))

local gossipButton = env.GossipAvailableQuestButtonMixin
local info = { questID = 5, questLevel = 12, title = "Q" }
gossipButton:Setup(info)
check(updated == 2, "a gossip quest gets its level")

set("QuestLevels", false)
header:SetText("Other")
env.QuestInfo_Display()
check(header:GetText() == "Other", "off, the title is left as the game set it")
gossipButton:Setup(info)
check(updated == 3, "off, gossip quests are left alone")

set("QuestLevels", true)
gossipButton:Setup(info)
check(updated == 5, "on again, a gossip quest gets its level once")
env.QuestInfo_Display()
check(header:GetText() == "[12] Other", "on again, titles get their level")
set("QuestLevels", false)

-- Flight Times

set("FlightTimes", true)
local bar = env.KKUI_FlightBar
check(bar ~= nil, "the flight bar is built")
local timer = env.KKUI_FlightTimer
check(timer ~= nil and timer:GetParent() == nil, "the flight is timed by a frame that runs with the UI hidden")
timer = timer or bar
sandbox:fire("TAXIMAP_OPENED")
env.TakeTaxiNode(2)
check(bar:IsShown(), "picking a destination shows the bar")
onTaxi = true
timer:GetScript("OnUpdate")(timer, 1)

-- Switched off in the air: the bar goes and the flight is not recorded.
set("FlightTimes", false)
check(not bar:IsShown(), "turning it off hides the bar")
sandbox.clock = sandbox.clock + 60
onTaxi = false
timer:GetScript("OnUpdate")(timer, 1)
local saved = env.KkthnxUIDB.flightTimes
check(saved and next(saved) == nil, "a flight dropped by the switch is not recorded")
env.TakeTaxiNode(2)
check(not bar:IsShown(), "off, taking a flight shows nothing")

-- The flight map loads while the feature is off: its pin hook stays quiet.
sandbox:fire("ADDON_LOADED", "Blizzard_FlightMap")
local pin = { taxiNodeData = { slotIndex = 2 } }
env.FlightMap_FlightPointPinMixin.OnMouseEnter(pin)
check(tooltipLines == 0, "off, the flight map tooltip gets no line")
oldPin:GetScript("OnEnter")(oldPin)
check(tooltipLines == 0, "off, an older pin adds no line either")

set("FlightTimes", true)
check(env.KKUI_FlightBar == bar, "switching on again reuses the bar")
sandbox:fire("TAXIMAP_OPENED")
env.TakeTaxiNode(2)
check(bar:IsShown(), "on again, a flight shows the bar")
env.FlightMap_FlightPointPinMixin.OnMouseEnter(pin)
check(tooltipLines == 1, "on again, the flight map tooltip gets its line")
oldPin:GetScript("OnEnter")(oldPin)
check(tooltipLines == 2, "on again, a pin made before the hook gets the line too")

-- Land with the bar hidden along with the UI, as on the AFK screen.
onTaxi = true
timer:GetScript("OnUpdate")(timer, 1)
bar:Hide()
sandbox.clock = sandbox.clock + 60
onTaxi = false
timer:GetScript("OnUpdate")(timer, 1)
local _, seconds = next(env.KkthnxUIDB.flightTimes)
check(seconds == 60, "a landing with the UI hidden saves the real time (got " .. tostring(seconds) .. ")")
check(not timer:IsShown(), "the timer stops after the landing")
set("FlightTimes", false)

check(#sandbox.errors == 0, "no errors: " .. tostring(sandbox.errors[1]))
