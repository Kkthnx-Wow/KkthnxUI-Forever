--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/Durability.lua
	Purpose:
		Pulse a warning in the middle of the screen while the most worn piece of
		gear is below a chosen percentage, and drop it once gear is repaired.

		Driven by the durability event, which fires when gear actually changes, so
		nothing polls. The check also runs on login and zone changes to catch a
		character that arrives already worn.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local floor = math.floor
local format = string.format

local alert

local function Check()
	local lowest = K.LowestDurability()
	local worst = lowest and lowest * 100
	if worst and worst < (C.QoL.DurabilityThreshold or 25) then
		alert:Pulse(format(L["Low Durability (%d%%)"], floor(worst)), 1, 0.27, 0.27)
	else
		alert:Clear()
	end
end

function Module:SetupDurability()
	alert = self:RegisterAlert("DurabilityAlert", L["Durability Warning"], "CENTER", 250)
	self:RegisterEvent("UPDATE_INVENTORY_DURABILITY", Check)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", Check)
	-- Switched on live there is no loading screen to wait for, so look now.
	Check()
end

-- For the threshold slider: look again with the new value while the warning
-- is running, rather than waiting for gear to wear or a loading screen.
function Module:RefreshDurability()
	if alert and C.QoL.LowDurability then
		Check()
	end
end

function Module:StopDurability()
	if alert then
		alert:Clear()
	end
end
