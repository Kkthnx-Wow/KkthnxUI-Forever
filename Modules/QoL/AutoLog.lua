--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/AutoLog.lua
	Purpose:
		Turn combat logging on when you zone into content worth logging and off
		again after you leave, so a raid night is recorded without a macro.

		Chosen by the instance type, not by a list of instances or difficulty IDs,
		so it keeps working as new content ships. Forever raids use their own
		difficulty IDs (20 Player, 40 Player and seasonal ones) and there is no
		Heroic, Mythic or Raid Finder, so every raid is logged and dungeons are not.

		Logging stops half a minute after leaving, so a quick trip out and back in
		keeps one unbroken log. A log you started yourself outside logged content is
		never stopped.
-----------------------------------------------------------------------------]]

local K, C, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local C_ChatInfo = C_ChatInfo
local GetInstanceInfo = GetInstanceInfo
local LoggingCombat = LoggingCombat

local STOP_DELAY = 30
-- Longer than the ten seconds the rate limit looks back.
local RETRY_DELAY = 12

-- Saved, because a /reload inside the instance would otherwise forget that we
-- turned logging on, and it would then run for the rest of the session.
local weStarted = false

local function SetStarted(value)
	weStarted = value
	if K.DB then
		K.DB.autoLogStarted = value or nil
	end
end
local stopTimer

local function ShouldLog()
	local _, instanceType = GetInstanceInfo()
	return instanceType == "raid"
end

local function CancelStop()
	if stopTimer then
		stopTimer:Cancel()
		stopTimer = nil
	end
end

-- LoggingCombat is rate limited across every addon and /combatlog. A refused call
-- answers nil and changes nothing, so nil never counts as "off".
local function IsLogging()
	return (C_ChatInfo.IsLoggingCombat())
end

-- Returns false while the game refuses.
local function StopLog()
	if IsLogging() then
		if LoggingCombat(false) ~= false then
			return false
		end
		K.Print(L["Combat logging stopped."])
	end
	SetStarted(false)
	return true
end

local function ScheduleStop(delay)
	CancelStop()
	stopTimer = C_Timer.NewTimer(delay, function()
		stopTimer = nil
		if not weStarted or (C.QoL.AutoLog and ShouldLog()) then
			return
		end
		if not StopLog() then
			ScheduleStop(RETRY_DELAY)
		end
	end)
end

local retryWaiting = false

local function Apply()
	if not C.QoL.AutoLog then
		return
	end
	if ShouldLog() then
		CancelStop()
		if not IsLogging() then
			-- The detailed log is what log sites expect. Set once, never undone.
			if GetCVar("advancedCombatLogging") ~= "1" then
				SetCVar("advancedCombatLogging", "1")
			end
			-- Only claim the log once it is really running.
			if LoggingCombat(true) or IsLogging() then
				SetStarted(true)
				K.Print(L["Combat logging started."])
			elseif not retryWaiting then
				retryWaiting = true
				C_Timer.After(RETRY_DELAY, function()
					retryWaiting = false
					Apply()
				end)
			end
		end
	elseif weStarted and not stopTimer then
		ScheduleStop(STOP_DELAY)
	end
end

-- The instance info settles a moment after the zone event.
local function OnZone()
	C_Timer.After(2, Apply)
end

function Module:SetupAutoLog()
	-- Only trust the saved flag while logging is still on.
	SetStarted(K.DB and K.DB.autoLogStarted and IsLogging() and true or false)
	-- Somebody turned our log off, so the next one is not ours to stop. Our own calls
	-- go through the local above and never reach this.
	self:SecureHook("LoggingCombat", function(newState)
		if newState == false and not IsLogging() then
			SetStarted(false)
		end
	end)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", OnZone)
	self:RegisterEvent("ZONE_CHANGED_NEW_AREA", OnZone)
	-- The zone event is already over when this starts after a fight.
	OnZone()
end

-- Runs at login and when the option is switched off, so a log we started does
-- not keep running without it.
function Module:RestoreAutoLog()
	if C.QoL.AutoLog or not (K.DB and K.DB.autoLogStarted) then
		return
	end
	weStarted = true
	CancelStop()
	if not StopLog() then
		ScheduleStop(RETRY_DELAY)
	end
end
