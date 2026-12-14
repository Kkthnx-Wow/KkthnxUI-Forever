--[[-----------------------------------------------------------------------------
	Addon: KkthnxUI
	File: Modules/QoL/AchievementShot.lua
	Purpose:
		Take a screenshot a moment after an achievement is earned, once the toast
		and the sound have settled, so the moment is kept without a keypress.
		Achievements already earned on another character of the account are skipped.
-----------------------------------------------------------------------------]]

local K = KkthnxUI[1]

local Module = K:GetModule("QoL")

local DELAY = 1.2

local function OnAchievement(_, _, _, alreadyEarned)
	if alreadyEarned then
		return
	end
	K.Coalesce("AchievementShot", DELAY, function()
		-- Turned off live during the delay, so no picture.
		if Module:IsFeatureRunning("AchievementShot") then
			Screenshot()
		end
	end)
end

function Module:SetupAchievementShot()
	self:RegisterEvent("ACHIEVEMENT_EARNED", OnAchievement)
end
