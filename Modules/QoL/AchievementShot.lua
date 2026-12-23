--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/AchievementShot.lua
	Purpose:
		Take a screenshot a moment after an achievement is earned, once the
		toast and the sound have settled. Achievements already earned on another
		character of the account are skipped.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local DELAY = 1.2

local function OnAchievement(_, _, _, alreadyEarned)
	if alreadyEarned then
		return
	end
	K.Coalesce("AchievementShot", DELAY, function()
		-- The feature can be switched off during the delay.
		if Module:IsFeatureRunning("AchievementShot") then
			Screenshot()
		end
	end)
end

function Module:SetupAchievementShot()
	self:RegisterEvent("ACHIEVEMENT_EARNED", OnAchievement)
end
