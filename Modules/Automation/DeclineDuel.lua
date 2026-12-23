--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/Automation/DeclineDuel.lua
	Purpose:
		Turns away duel requests, hides the popup and says who was declined, once per
		player every few minutes. Duels to the death, on hardcore realms, have an
		event and popups of their own. Forever has no pet battles, so there are no pet
		duels to turn away.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("Automation")

local format = string.format
local CancelDuel = CancelDuel
local StaticPopup_Hide = StaticPopup_Hide
local GetTime = GetTime
local UNKNOWN = _G.UNKNOWN or "Unknown"

local QUIET = 300 -- seconds before the same player is named again
local lastNamed = {}

function Module:DUEL_REQUESTED(_, name)
	if not C.Automation.DeclineDuels then
		return
	end
	CancelDuel()
	StaticPopup_Hide("DUEL_REQUESTED")
	StaticPopup_Hide("DUEL_TO_THE_DEATH_REQUESTED")
	name = name or UNKNOWN
	local now = GetTime()
	if now - (lastNamed[name] or -QUIET) >= QUIET then
		lastNamed[name] = now
		K.Print(format(L["Declined a duel from %s."], name))
	end
end

function Module:SetupDeclineDuel()
	self:RegisterEvent("DUEL_REQUESTED", "DUEL_REQUESTED")
	self:RegisterEvent("DUEL_TO_THE_DEATH_REQUESTED", "DUEL_REQUESTED")
end
