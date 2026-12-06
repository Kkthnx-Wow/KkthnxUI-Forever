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

local K, _, L = KkthnxUI[1], KkthnxUI[2], KkthnxUI[3]

local Module = K:GetModule("QoL")

local GetInstanceInfo = GetInstanceInfo
local LoggingCombat = LoggingCombat

local STOP_DELAY = 30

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

local function Apply()
	if ShouldLog() then
		CancelStop()
		if not LoggingCombat() then
			-- The detailed log is what log sites expect. Set once, never undone.
			if GetCVar("advancedCombatLogging") ~= "1" then
				SetCVar("advancedCombatLogging", "1")
			end
			-- The call is rate limited across every addon and /combatlog, so it can
			-- be refused. Only claim the log once it is really running.
			LoggingCombat(true)
			if LoggingCombat() then
				SetStarted(true)
				K.Print(L["Combat logging started."])
			end
		end
	elseif weStarted and not stopTimer then
		stopTimer = C_Timer.NewTimer(STOP_DELAY, function()
			stopTimer = nil
			if weStarted and not ShouldLog() then
				SetStarted(false)
				if LoggingCombat() then
					LoggingCombat(false)
					K.Print(L["Combat logging stopped."])
				end
			end
		end)
	end
end

-- The instance info settles a moment after the zone event.
local function OnZone()
	C_Timer.After(2, Apply)
end

function Module:SetupAutoLog()
	-- Only trust the saved flag while logging is still on.
	SetStarted(K.DB and K.DB.autoLogStarted and LoggingCombat() and true or false)
	self:RegisterEvent("PLAYER_ENTERING_WORLD", OnZone)
	self:RegisterEvent("ZONE_CHANGED_NEW_AREA", OnZone)
end
