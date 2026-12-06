--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/DeclineDuel.lua
	Purpose:
		Turn away duel requests, hide the popup, and say who was declined. The
		event registers once and the handler checks its toggle when it fires, so
		switching it on or off needs no reload. Forever has no pet battles, so
		there are no pet duels to turn away.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local format = string.format
local CancelDuel = CancelDuel
local StaticPopup_Hide = StaticPopup_Hide
local UNKNOWN = _G.UNKNOWN or "Unknown"

function Module:DUEL_REQUESTED(_, name)
	if not C.Automation.DeclineDuels then
		return
	end
	CancelDuel()
	StaticPopup_Hide("DUEL_REQUESTED")
	K.Print(format(L["Declined a duel from %s."], name or UNKNOWN))
end

function Module:SetupDeclineDuel()
	self:RegisterEvent("DUEL_REQUESTED", "DUEL_REQUESTED")
end
