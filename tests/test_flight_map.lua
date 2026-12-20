-- Open Flight Map: talking to a flight master picks the flight option, unless
-- Shift is held or a quest waits there, and Skip Gossip leaves it alone.
local env = sandbox.env
local K, C = sandbox:loadCore()
sandbox:setupConfig({})

local TAXI, CHAT = 132057, 132053
local shift, options, active, available, picked = false, {}, {}, 0, {}
env.IsShiftKeyDown = function()
	return shift
end
env.GetInstanceInfo = function()
	return "Durotar", "none"
end
env.C_PlayerInteractionManager = nil
env.Enum = { GossipOptionStatus = { Available = 0, Unavailable = 1, Locked = 2, AlreadyComplete = 3 } }
env.C_GossipInfo = {
	GetOptions = function()
		return options
	end,
	GetActiveQuests = function()
		return active
	end,
	GetAvailableQuests = function()
		return {}
	end,
	GetNumActiveQuests = function()
		return #active
	end,
	GetNumAvailableQuests = function()
		return available
	end,
	SelectOption = function(id)
		picked[#picked + 1] = id
	end,
}
sandbox:load("Modules/QoL/Core.lua")
sandbox:load("Modules/QoL/FlightMap.lua")
sandbox:load("Modules/Automation/Core.lua")
sandbox:load("Modules/Automation/Gossip.lua")
local QoL, Auto = sandbox:module("QoL"), sandbox:module("Automation")

local onGossip
local register = QoL.RegisterEvent
QoL.RegisterEvent = function(self, event, fn)
	if event == "GOSSIP_SHOW" then
		onGossip = fn
	end
	return register(self, event, fn)
end
QoL.enabled = true
C.QoL.FlightMap = true
QoL:ApplyFeature("FlightMap")
check(QoL:IsFeatureRunning("FlightMap") and type(onGossip) == "function", "the feature starts without a reload")

local function Talk(list)
	options, picked = list, {}
	onGossip()
	return picked[1], #picked
end
local fly = { gossipOptionID = 7, icon = TAXI, status = 0 }
local chat = { gossipOptionID = 8, icon = CHAT, status = 0 }

check(Talk({ fly }) == 7, "a lone flight option is picked")
check(Talk({ chat, fly }) == 7, "and found among others")
check(Talk({ chat, { gossipOptionID = 9, icon = CHAT, overrideIconID = TAXI, status = 0 } }) == 9, "also by its override icon")
check(Talk({ chat }) == nil and Talk({}) == nil, "other NPCs are left alone")
check(Talk({ { gossipOptionID = 7, icon = TAXI, status = 1 } }) == nil, "an option that is not available is not picked")
shift = true
check(Talk({ fly }) == nil, "Shift keeps the conversation")
shift = false
available = 1
check(Talk({ fly }) == nil, "a quest on offer keeps it too")
available = 0
active = { { questID = 1, isComplete = true } }
check(Talk({ fly }) == nil, "and so does one to hand in")
active = { { questID = 1, isComplete = false } }
check(Talk({ fly }) == 7, "an unfinished quest does not")
active = {}

-- Skip Gossip
C.AutoQuest.SkipGossip = true
options, picked = { fly }, {}
Auto:HandleGossipSkip()
check(#picked == 0, "Skip Gossip never picks a flight option")
options = { chat }
Auto:HandleGossipSkip()
check(picked[1] == 8, "and still picks another lone option")

C.QoL.FlightMap = false
QoL:ApplyFeature("FlightMap")
check(not QoL:IsFeatureRunning("FlightMap"), "and it stops without a reload")
