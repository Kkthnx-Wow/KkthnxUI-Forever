--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/ShutdownWarning.lua
	Purpose:
		Warn in the middle of the screen when the server announces a restart or
		shutdown, so a chat line is not the only notice.

		Read from the server's own system lines, "[SERVER] Restart in 1:30",
		"[SERVER] Shutdown in 14:00" and "[SERVER] Restart cancelled". These are
		sent by the server itself and are not one of the game's strings, so the
		feature only works on realms that send them.

		More than a minute out, each server line flashes once, so a long countdown
		does not sit on screen for a quarter of an hour. The last minute stays up
		and counts down every second, with the raid warning sound as it starts and
		again at ten seconds. A one second ticker runs only while a countdown is
		known.
-----------------------------------------------------------------------------]]

local K, L = KkthnxUI[1], KkthnxUI[3]

local Module = K:GetModule("QoL")

local IsSecret = K.IsSecret
local ceil = math.ceil
local floor = math.floor
local format = string.format
local gmatch = string.gmatch
local match = string.match
local tonumber = tonumber
local type = type
local GetTime = GetTime
local PlaySound = PlaySound
local C_Timer = C_Timer

local FINAL = 60
local LAST_CALL = 10

local alert
local ticker
local kind -- "Restart" or "Shutdown", the word the server used
local deadline -- GetTime() when the countdown reaches zero
local shown, finalWarned, lastCall

local function Label(seconds)
	local clock
	if seconds >= 3600 then
		clock = format("%d:%02d:%02d", floor(seconds / 3600), floor(seconds % 3600 / 60), seconds % 60)
	else
		clock = format("%d:%02d", floor(seconds / 60), seconds % 60)
	end
	if kind == "Shutdown" then
		return format(L["Server shutdown in %s"], clock)
	end
	return format(L["Server restart in %s"], clock)
end

-- "0:45", "14:00" or "1:00:00" in seconds.
local function ToSeconds(text)
	local total, parts = 0, 0
	for part in gmatch(text, "%d+") do
		total = total * 60 + tonumber(part)
		parts = parts + 1
	end
	if parts == 0 or parts > 3 then
		return nil
	end
	return total
end

local function Reset()
	if ticker then
		ticker:Cancel()
		ticker = nil
	end
	kind, deadline, shown, finalWarned, lastCall = nil, nil, nil, nil, nil
end

local function Tick()
	local left = deadline and deadline - GetTime()
	if not left or left <= 0 then
		Reset()
		alert:Clear()
		return
	end
	local seconds = ceil(left)
	if seconds > FINAL then
		return
	end
	if not finalWarned then
		finalWarned = true
		PlaySound(SOUNDKIT.RAID_WARNING, "Master")
	elseif seconds <= LAST_CALL and not lastCall then
		lastCall = true
		PlaySound(SOUNDKIT.RAID_WARNING, "Master")
	end
	-- Pulse restarts the animation, so it is only called when the text changes.
	if shown ~= seconds then
		shown = seconds
		alert:Pulse(Label(seconds), 1, 0.27, 0.27)
	end
end

local function OnSystemMessage(_, _, msg)
	if type(msg) ~= "string" or IsSecret(msg) then
		return
	end

	local word, clock = match(msg, "^%[SERVER%] (%a+) in ([%d:]+)")
	if word == "Restart" or word == "Shutdown" then
		local seconds = ToSeconds(clock)
		if not seconds then
			return
		end
		local first = deadline == nil
		kind, deadline = word, GetTime() + seconds
		if not ticker then
			ticker = C_Timer.NewTicker(1, Tick)
		end
		if seconds > FINAL then
			-- A countdown pushed back out of the last minute warns again later.
			shown, finalWarned, lastCall = nil, nil, nil
			if first then
				PlaySound(SOUNDKIT.RAID_WARNING, "Master")
			end
			alert:Flash(Label(seconds), 1, 0.27, 0.27)
		else
			Tick()
		end
		return
	end

	word = match(msg, "^%[SERVER%] (%a+) cancelled")
	if word == "Restart" or word == "Shutdown" then
		Reset()
		alert:Flash(word == "Shutdown" and L["Server shutdown cancelled"] or L["Server restart cancelled"], 0.3, 1, 0.3)
	end
end

function Module:SetupShutdownWarning()
	alert = self:RegisterAlert("ShutdownAlert", L["Server Restart Warning"], "CENTER", 290)
	self:RegisterEvent("CHAT_MSG_SYSTEM", OnSystemMessage)
end

function Module:StopShutdownWarning()
	Reset()
	if alert then
		alert:Clear()
	end
end
