--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/FlightMap.lua
	Purpose:
		Open the flight map as soon as you talk to a flight master, without the
		click on the flight option first. The option is known by its icon, so this
		works in every language. Shift held leaves the conversation open, and so
		does a quest to pick up or hand in there.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local ipairs = ipairs
local C_GossipInfo = C_GossipInfo
local IsShiftKeyDown = IsShiftKeyDown
local IsSecret = K.IsSecret

-- Interface/GossipFrame/TaxiGossipIcon
local TAXI_ICON = 132057
local AVAILABLE = Enum.GossipOptionStatus and Enum.GossipOptionStatus.Available or 0

-- Whether a gossip option opens the flight map. Skip Gossip (Automation) asks
-- too, so it leaves flight masters alone.
function K.IsFlightOption(option)
	local icon, override = option.icon, option.overrideIconID
	return (not IsSecret(icon) and icon == TAXI_ICON) or (not IsSecret(override) and override == TAXI_ICON)
end

local function HasQuestBusiness()
	if C_GossipInfo.GetNumAvailableQuests() > 0 then
		return true
	end
	for _, quest in ipairs(C_GossipInfo.GetActiveQuests()) do
		if IsSecret(quest.isComplete) or quest.isComplete then
			return true
		end
	end
	return false
end

local function OnGossip()
	if IsShiftKeyDown() then
		return
	end
	for _, option in ipairs(C_GossipInfo.GetOptions()) do
		if K.IsFlightOption(option) then
			local id, status = option.gossipOptionID, option.status
			if IsSecret(id) or IsSecret(status) or not id then
				return
			end
			if (status == nil or status == AVAILABLE) and not HasQuestBusiness() then
				C_GossipInfo.SelectOption(id)
			end
			return
		end
	end
end

function Module:SetupFlightMap()
	self:RegisterEvent("GOSSIP_SHOW", OnGossip)
end
