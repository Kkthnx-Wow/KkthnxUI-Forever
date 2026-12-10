--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/HideErrors.lua
	Purpose:
		Quiet the red error text in the middle of the screen ("Not enough rage",
		"Ability is not ready yet") and keep the few that matter: full bags, a full
		quest log, being dead, and the group kick messages.

		The error frame is not modified. It is told to stop listening for error
		messages, and this file listens in its place and hands the allowed ones
		back through AddMessage. Turning the option off and reloading restores the
		stock behaviour.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local IsSecret = K.IsSecret
local UIErrorsFrame = UIErrorsFrame
local find = string.find

-- Messages that stay. Built when the feature starts so the globals are read once.
local keep = {}

-- Listed by name, since a missing string would end an ipairs walk early and
-- drop every message after it.
local KEEP_NAMES = {
	"ERR_INV_FULL",
	"ERR_QUEST_LOG_FULL",
	"ERR_RAID_GROUP_ONLY",
	"ERR_PET_SPELL_DEAD",
	"ERR_PLAYER_DEAD",
	"ERR_PARTY_LFG_BOOT_LIMIT",
	"ERR_PARTY_LFG_BOOT_DUNGEON_COMPLETE",
	"ERR_PARTY_LFG_BOOT_IN_COMBAT",
	"ERR_PARTY_LFG_BOOT_IN_PROGRESS",
	"ERR_PARTY_LFG_BOOT_LOOT_ROLLS",
	"ERR_PARTY_LFG_TELEPORT_IN_COMBAT",
	"SPELL_FAILED_TARGET_NO_POCKETS",
	"ERR_ALREADY_PICKPOCKETED",
}

local function BuildKeepList()
	for _, name in ipairs(KEEP_NAMES) do
		local message = _G[name]
		if message then
			keep[message] = true
		end
	end
end

-- The "not eligible to kick" line is a format string, so it is matched as a
-- pattern. Built once, with the format's own placeholder turned into a wildcard.
local notEligible
-- True while this module holds UI_ERROR_MESSAGE in place of the game's frame.
local tookErrors = false

local function IsKept(message)
	if keep[message] then
		return true
	end
	return notEligible and find(message, notEligible) ~= nil
end

local function OnError(_, _, messageType, message)
	if not message or IsSecret(message) then
		return
	end
	if IsKept(message) then
		-- The frame's own path keeps the message type, so a repeat flashes the
		-- line already up instead of stacking, and the error sound still plays.
		if UIErrorsFrame.TryDisplayMessage and _G.RED_FONT_COLOR and messageType and not IsSecret(messageType) then
			UIErrorsFrame:TryDisplayMessage(messageType, message, _G.RED_FONT_COLOR:GetRGB())
		else
			UIErrorsFrame:AddMessage(message, 1, 0.1, 0.1, 1)
		end
	end
end

function Module:SetupHideErrors()
	BuildKeepList()
	if _G.ERR_PARTY_LFG_BOOT_NOT_ELIGIBLE_S then
		-- Escape the pattern characters, then turn the %s placeholder into a wildcard.
		local escaped = _G.ERR_PARTY_LFG_BOOT_NOT_ELIGIBLE_S:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
		notEligible = "^" .. escaped:gsub("%%s", ".+") .. "$"
	end

	-- Remember whether the game's frame had the event, since a console setting can
	-- have turned it off on purpose, and only hand back what was taken.
	if UIErrorsFrame:IsEventRegistered("UI_ERROR_MESSAGE") then
		tookErrors = true
		UIErrorsFrame:UnregisterEvent("UI_ERROR_MESSAGE")
	end
	self:RegisterEvent("UI_ERROR_MESSAGE", OnError)
end

-- Turned off live, hand the errors back to the game's own frame.
function Module:StopHideErrors()
	if tookErrors then
		tookErrors = false
		UIErrorsFrame:RegisterEvent("UI_ERROR_MESSAGE")
	end
end
